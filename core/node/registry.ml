open Jsonkit.Primitives

module Folder = struct
  type t = { real : string; device : int; inode : int }
  type error = Missing of string | Not_a_directory of string

  let resolve path =
    match Unix.realpath path with
    | exception Unix.Unix_error _ -> Error (`Folder (Missing path))
    | real -> (
        match Unix.stat real with
        | { Unix.st_kind = S_DIR; st_dev; st_ino; _ } -> Ok { real; device = st_dev; inode = st_ino }
        | _ -> Error (`Folder (Not_a_directory path))
        | exception Unix.Unix_error _ -> Error (`Folder (Missing path)))

  type identity = Same | Other

  let compared a b = match a.device = b.device && a.inode = b.inode with true -> Same | false -> Other
  let make ~real ~device ~inode = { real; device; inode }

  let json_of_error error =
    Fault.json (match error with Missing path -> { (Fault.coded Folder_missing) with path = Some path } | Not_a_directory path -> { (Fault.coded Not_a_directory) with path = Some path })
end

type entry = { id : string; folder : Folder.t }
type t = { next : int; entries : entry list }

type opened =
  | Added of entry
  | Known of entry
  | Moved of { entry : entry; from : string }
  | Replaced of { entry : entry; gone : entry }

type error = Malformed of string

let empty = { next = 1; entries = [] }

let open_ t (folder : Folder.t) =
  let fresh entries =
    let entry = { id = Printf.sprintf "p%d" t.next; folder } in
    ({ next = t.next + 1; entries = entries @ [ entry ] }, entry)
  in
  match
    ( List.find_opt (fun (known : entry) -> match Folder.compared known.folder folder with Same -> true | Other -> false) t.entries,
      List.find_opt (fun (known : entry) -> known.folder.real = folder.real) t.entries )
  with
  | Some known, _ when known.folder.real = folder.real -> (t, Known known)
  | Some known, standing ->
      let moved = { known with folder } and displaced = Option.map (fun (standing : entry) -> standing.id) standing in
      let entries =
        List.filter_map
          (fun (other : entry) -> if other.id = known.id then Some moved else if Some other.id = displaced then None else Some other)
          t.entries
      in
      ({ t with entries }, Moved { entry = moved; from = known.folder.real })
  | None, Some gone ->
      let t, entry = fresh (List.filter (fun (other : entry) -> other.id <> gone.id) t.entries) in
      (t, Replaced { entry; gone })
  | None, None ->
      let t, entry = fresh t.entries in
      (t, Added entry)

let find t id = List.find_opt (fun entry -> entry.id = id) t.entries

let close t id =
  Option.fold ~none:(t, None)
    ~some:(fun entry -> ({ t with entries = List.filter (fun other -> other.id <> id) t.entries }, Some entry))
    (find t id)

let entries t = t.entries

(** A project as [registry.json] keeps it. *)
type kept = { id : string; path : string; device : int; inode : int } [@@deriving json]

type file = { next : int; projects : kept list } [@@deriving json]

let to_json (t : t) =
  (file_to_json { next = t.next; projects = List.map (fun { id; folder } -> { id; path = folder.real; device = folder.device; inode = folder.inode }) t.entries } :> Yojson.Safe.t)

let of_json json =
  Result.map_error
    (fun (`Derived _) -> `Registry (Malformed "not a registry this version writes"))
    (Derived.read
       (fun json ->
         let file = file_of_json json in
         { next = file.next; entries = List.map (fun { id; path; device; inode } -> { id; folder = Folder.make ~real:path ~device ~inode }) file.projects })
       json)

let saved path =
  match Yojson.Safe.from_file path with
  | exception (Sys_error _ | Yojson.Json_error _) -> empty
  | json -> Result.value ~default:empty (Result.map_error ignore (of_json json))
