open QCheck2

(** What an entry on disk is. *)
type kind = File | Directory

(** A change the Explorer asks of the workspace, on paths given as their segments. *)
type change =
  | Create_file of string list
  | Create_directory of string list
  | Rename of string list * string list
  | Delete of string list

(** How a call ended: done, or refused with the workspace's code. *)
type outcome = Done | Refused of string

(** What the project holds, as the workspace should list it: every entry by its segments, in the order of a walk. *)
module Project = struct
  type t = (string list * kind) list

  let empty : t = []
  let parent path = List.rev (List.tl (List.rev path))
  let find project path = List.assoc_opt path project

  let rec under prefix path =
    match (prefix, path) with
    | [], rest -> Some rest
    | p :: ps, q :: qs when p = q -> under ps qs
    | _ :: _, _ -> None

  let file_above project path =
    List.find_opt (fun (entry, kind) -> kind = File && List.length entry < List.length path && Option.is_some (under entry path)) project

  let add project path kind = List.sort compare ((path, kind) :: List.remove_assoc path project)

  let rec ensured project = function
    | [] -> project
    | path -> Option.fold ~none:(add (ensured project (parent path)) path Directory) ~some:(fun _ -> project) (find project path)

  let apply project = function
    | Create_file path -> (
        match file_above project path with
        | Some _ -> (project, Refused "uncreatable")
        | None ->
            let project = ensured project (parent path) in
            Option.fold ~none:(add project path File, Done) ~some:(fun _ -> (project, Refused "exists")) (find project path))
    | Create_directory path -> (
        match file_above project path with
        | Some _ -> (project, Refused "uncreatable")
        | None ->
            let project = ensured project path in
            (project, match find project path with Some File -> Refused "not_directory" | Some Directory | None -> Done))
    | Rename (source, target) -> (
        match (find project target, file_above project target) with
        | Some _, _ -> (project, Refused "exists")
        | None, Some _ -> (project, Refused "unreadable")
        | None, None -> (
            let project = ensured project (parent target) in
            match (find project source, under source target) with
            | None, _ | Some _, Some _ -> (project, Refused "unrenamable")
            | Some _, None ->
                ( List.sort compare
                    (List.map (fun (path, kind) -> Option.fold ~none:(path, kind) ~some:(fun rest -> (target @ rest, kind)) (under source path)) project),
                  Done )))
    | Delete path -> (
        match find project path with
        | None -> (project, Refused "untrashable")
        | Some _ -> (List.filter (fun (entry, _) -> Option.is_none (under path entry)) project, Done))
end

let segment = Gen.oneof_list [ "a"; "b"; "é d" ]
let path = Gen.(list_size (int_range 1 3) segment)

let change =
  Gen.(
    oneof_weighted
      [
        (3, map (fun path -> Create_file path) path);
        (3, map (fun path -> Create_directory path) path);
        (3, map2 (fun source target -> Rename (source, target)) path path);
        (2, map (fun path -> Delete path) path);
      ])

let joined = String.concat "/"

let print_change = function
  | Create_file path -> "create file " ^ joined path
  | Create_directory path -> "create folder " ^ joined path
  | Rename (source, target) -> "rename " ^ joined source ^ " to " ^ joined target
  | Delete path -> "delete " ^ joined path

let call tools name arguments =
  match List.find_opt (fun (tool : Tool.t) -> tool.name = name) tools with
  | None -> Test.fail_reportf "no tool %s" name
  | Some tool -> (match tool.run (`Assoc arguments) with Ok _ -> Done | Error (failure : Tool.failure) -> Refused failure.code)

let run tools = function
  | Create_file path -> call tools "create_file" [ ("path", `String (joined path)) ]
  | Create_directory path -> call tools "create_directory" [ ("path", `String (joined path)) ]
  | Rename (source, target) -> call tools "rename_path" [ ("from", `String (joined source)); ("to", `String (joined target)) ]
  | Delete path -> call tools "delete_path" [ ("path", `String (joined path)) ]

let listed ?(given = []) tools =
  match List.find_opt (fun (tool : Tool.t) -> tool.name = "directory_tree") tools with
  | None -> Test.fail_reportf "no directory_tree"
  | Some tool -> (
      match tool.run (`Assoc given) with
      | Error (failure : Tool.failure) -> Test.fail_reportf "directory_tree refused: %s" failure.text
      | Ok answer ->
          List.map
            (fun entry ->
              let open Yojson.Basic.Util in
              let segments = String.split_on_char '/' (to_string (member "path" entry)) in
              let kind = match to_string (member "kind" entry) with "directory" -> Directory | _ -> File in
              (segments, kind, to_int (member "depth" entry)))
            Yojson.Basic.Util.(to_list (member "entries" answer)))

let show_outcome = function Done -> "done" | Refused code -> code
let show_entries entries = String.concat ", " (List.map (fun (path, kind) -> joined path ^ match kind with Directory -> "/" | File -> "") entries)

let () =
  let count = Pbt.count 60 in
  Pbt.run
    [
      Test.make ~name:"create, rename and delete in any order keep the listed tree equal to the disk, and each call answers as the disk allows"
        ~count ~print:(fun changes -> String.concat "; " (List.map print_change changes))
        Gen.(list_size (int_range 1 14) change)
        (fun changes ->
          let root = Pbt.temp_dir "teaide-pbt-files" in
          let tools = Files.tools root in
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)))
            (fun () ->
              ignore
                (List.fold_left
                   (fun project change ->
                     let expected, predicted = Project.apply project change in
                     let answered = run tools change in
                     let tree = listed tools in
                     if answered <> predicted then
                       Test.fail_reportf "%s answered %s, expected %s" (print_change change) (show_outcome answered) (show_outcome predicted)
                     else if List.map (fun (path, kind, _) -> (path, kind)) tree <> expected then
                       Test.fail_reportf "after %s the tree lists %s, the disk holds %s" (print_change change)
                         (show_entries (List.map (fun (path, kind, _) -> (path, kind)) tree))
                         (show_entries expected)
                     else if List.exists (fun (path, _, depth) -> depth <> List.length path - 1) tree then
                       Test.fail_reportf "after %s a depth disagrees with its path" (print_change change)
                     else expected)
                   Project.empty changes);
              true));
      Test.make ~name:"a number, a yes or no and a list of paths read the same whether a model writes them as JSON or as text" ~count
        ~print:Print.(triple int bool (list string))
        Gen.(triple (int_range 0 30) bool (list_size (int_range 1 3) (oneof_list [ "a.txt"; "b/c.txt"; "b"; "missing.txt" ])))
        (fun (limit, caseless, paths) ->
          let root = Pbt.temp_dir "teaide-pbt-arguments" in
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)))
            (fun () ->
              Sys.mkdir (Filename.concat root "b") 0o755;
              List.iter
                (fun (name, text) -> Out_channel.with_open_bin (Filename.concat root name) (fun channel -> output_string channel text))
                [ ("a.txt", "Zorb zorb\nzorb\n"); ("b/c.txt", "ZORB\n") ];
              let tool = List.find (fun (tool : Tool.t) -> tool.name = "find_replace") (Files.tools root) in
              let asked number flag listed =
                Result.map Yojson.Basic.to_string
                  (Result.map_error
                     (fun (failure : Tool.failure) -> failure.code)
                     (tool.run
                        (`Assoc
                           [
                             ("pattern", `String "zorb"); ("replacement", `String "x"); ("limit", number); ("ignoreCase", flag); ("paths", listed);
                           ])))
              in
              let as_json = asked (`Int limit) (`Bool caseless) (`List (List.map (fun path -> `String path) paths)) in
              let as_text = asked (`String (string_of_int limit)) (`String (string_of_bool caseless)) (`String (String.concat "\n" paths)) in
              as_json = as_text || Test.fail_reportf "as JSON %s, as text %s" (Result.fold ~ok:Fun.id ~error:Fun.id as_json) (Result.fold ~ok:Fun.id ~error:Fun.id as_text)));
      Test.make ~name:"a failure goes to a client as its code and an id of null, a name, a number or its own value, as before"
        ~count:(Pbt.count 200)
        Gen.(pair Pbt.key (oneof [ return (Tool.Nothing, `Null); map (fun name -> (Tool.Named name, `String name)) Pbt.utf8; map (fun n -> (Tool.Numbered n, `Int n)) int; map (fun json -> (Tool.Described (Yojson.Safe.to_basic json), Yojson.Safe.to_basic json)) Pbt.json ]))
        (fun (code, (id, written)) ->
          let said = Tool.coded { code; id; text = "" } in
          Yojson.Basic.equal said (`Assoc [ ("code", `String code); ("id", written) ]) || Test.fail_reportf "%s" (Yojson.Basic.to_string said));
      Test.make ~name:"a call without a required argument is refused as missing_argument, naming the first the tool declares" ~count:1 Gen.unit
        (fun () ->
          List.for_all
            (fun (tool : Tool.t) ->
              let required =
                match tool.schema with
                | `Assoc fields -> (
                    match List.assoc_opt "required" fields with Some (`List keys) -> List.rev_map Yojson.Basic.Util.to_string keys | _ -> [])
                | _ -> []
              in
              match required with
              | [] -> true
              | first :: _ -> (
                  match tool.run (`Assoc []) with
                  | Error { code = "missing_argument"; id = Named key; _ } -> key = first || Test.fail_reportf "%s names %s, not %s" tool.name key first
                  | Ok _ | Error _ -> Test.fail_reportf "%s answers a call without %s" tool.name (String.concat ", " required)))
            (Files.tools (Pbt.temp_dir "teaide-pbt-required")));
      Test.make ~name:"no reading tool follows a symlink in the project out of it: grep, search and the tree keep to the project"
        ~count:(Pbt.count 30)
        Gen.(pair (oneof_list [ "grep"; "search_files"; "directory_tree"; "read_file" ]) (oneof_list [ `File; `Folder ]))
        (fun (name, linked) ->
          let outside = Pbt.temp_dir "teaide-pbt-outside" and root = Pbt.temp_dir "teaide-pbt-linked" in
          let mark = "TEAIDE_LINK_MARK" in
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root ^ " " ^ Filename.quote outside)))
            (fun () ->
              Out_channel.with_open_bin (Filename.concat outside "config") (fun channel -> output_string channel (mark ^ "\n"));
              Out_channel.with_open_bin (Filename.concat root "a.txt") (fun channel -> output_string channel "plain\n");
              (match linked with
              | `File -> Unix.symlink (Filename.concat outside "config") (Filename.concat root "linked")
              | `Folder -> Unix.symlink outside (Filename.concat root "linked"));
              let tool = List.find (fun (tool : Tool.t) -> tool.name = name) (Files.tools root) in
              let arguments =
                match name with
                | "read_file" -> [ ("path", `String (match linked with `File -> "linked" | `Folder -> "linked/config")) ]
                | _ -> [ ("pattern", `String mark); ("query", `String "config") ]
              in
              let said = Result.fold ~ok:Yojson.Basic.to_string ~error:(fun (failure : Tool.failure) -> failure.code) (tool.run (`Assoc arguments)) in
              let rec holds at = at + String.length mark <= String.length said && (String.sub said at (String.length mark) = mark || holds (at + 1)) in
              let rec names at = at + 14 <= String.length said && (String.sub said at 14 = "linked/config\"" || names (at + 1)) in
              (not (holds 0 || names 0)) || Test.fail_reportf "%s answered %s" name said));
      Test.make ~name:"the tree of open folders holds the root, those folders, and at most one entry of any other, each as the whole tree has it"
        ~count:(Pbt.count 40)
        Gen.(pair (list_size (int_range 1 25) (list_size (int_range 1 4) (oneof_list [ "a"; "b"; "c"; "d" ]))) (list_size (int_range 0 5) (list_size (int_range 1 3) (oneof_list [ "a"; "b"; "c"; "d" ]))))
        (fun (files, opened) ->
          let root = Pbt.temp_dir "teaide-pbt-opened" in
          let tools = Files.tools root in
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)))
            (fun () ->
              List.iter (fun path -> ignore (call tools "create_file" [ ("path", `String (joined path)) ])) files;
              let whole = listed tools in
              let some = listed ~given:[ ("open", `List (List.map (fun path -> `String (joined path)) opened)) ] tools in
              let inside folder tree = List.filter (fun (path, _, _) -> Project.parent path = folder) tree in
              let rec reached folder = match folder with [] -> true | _ -> List.mem folder opened && reached (Project.parent folder) in
              let folders = [] :: List.filter_map (function path, Directory, _ -> Some path | _, File, _ -> None) whole in
              List.for_all (fun entry -> List.mem entry whole) some
              && List.for_all
                   (fun folder ->
                     match (reached folder, folder = [] || reached (Project.parent folder)) with
                     | true, _ -> inside folder some = inside folder whole
                     | false, true -> List.length (inside folder some) = min 1 (List.length (inside folder whole))
                     | false, false -> inside folder some = [])
                   folders));
      Test.make ~name:"a folder linked into itself is listed once, and a project of more than 20,000 entries ends at 20,000, the root's own among them" ~count:1 Gen.unit
        (fun () ->
          let root = Pbt.temp_dir "teaide-pbt-wide" in
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)))
            (fun () ->
              List.iter (fun name -> Unix.mkdir (Filename.concat root name) 0o755) [ "a"; "b" ];
              Unix.symlink root (Filename.concat (Filename.concat root "a") "round");
              Unix.symlink (Filename.concat root "a") (Filename.concat (Filename.concat root "b") "again");
              let small = listed (Files.tools root) in
              let made name = close_out (open_out_bin (Filename.concat root name)) in
              List.iter (fun at -> made (Printf.sprintf "a/%05d" at)) (List.init 21_000 Fun.id);
              made "z";
              let wide = listed (Files.tools root) in
              List.map (fun (path, _, _) -> joined path) small = [ "a"; "a/round"; "b"; "b/again" ]
              && List.length wide = 20_000
              && List.mem ([ "z" ], File, 0) wide));
    ]
