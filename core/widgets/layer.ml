open Lwt.Syntax

module Name = struct
  type t = Name of string [@@unboxed]

  let parsed text =
    match List.of_seq (String.to_seq text) with
    | 'A' .. 'Z' :: rest when List.length rest < 64 && List.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) rest ->
        Some (Name text)
    | _ -> None

  let widget (Name name) = Protocol.Widget_id name
  let to_string (Name name) = name
end

type t = { project : string; folder : Servers.Root.t }

let personal ~config ~project = { project; folder = Servers.Root.placed ~project (Filename.concat config "widgets") }
let shared ~project = { project; folder = Inside [ ".teaide"; "workspace"; "widgets" ] }
let granted layer = Result.map_error (fun (`Root report) -> `Layer report) (Servers.Root.granted ~project:layer.project layer.folder)
let file layer name = Filename.concat (Servers.Root.directory ~project:layer.project layer.folder) (Name.to_string name ^ ".elm")

let held layer =
  match Sys.readdir (Servers.Root.directory ~project:layer.project layer.folder) with
  | exception Sys_error _ -> []
  | names ->
      List.filter_map
        (fun file_name ->
          Option.bind (Filename.chop_suffix_opt ~suffix:".elm" file_name) (fun base ->
              Option.bind (Name.parsed base) (fun name ->
                  match In_channel.with_open_bin (file layer name) In_channel.input_all with
                  | text -> Some (name, text)
                  | exception Sys_error _ -> None)))
        (List.sort String.compare (Array.to_list names))

let reached layer name =
  Result.bind (granted layer) (fun (os, folder) ->
      Result.map
        (fun path -> (Os.workspace os, path))
        (Result.map_error
           (fun (`Tools _) -> `Layer ("not a widget file: " ^ Name.to_string name))
           (Tools.Path.of_rooted ((folder :> string) ^ "/" ^ Name.to_string name ^ ".elm"))))

let failed (`Tools (Tools.Not_found report | Denied report | Conflict report | Unavailable report)) = `Layer report

let written layer name source =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun (workspace, path) -> Lwt.map (Result.map_error failed) (Tools.write workspace path source))
    (reached layer name)

let restored layer name earlier =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun (workspace, path) ->
      let* now = Tools.read workspace path in
      match (now, earlier) with
      | Error (`Tools (Tools.Not_found _)), None -> Lwt.return_ok ()
      | Error (`Tools (Tools.Not_found _)), Some source -> Lwt.map (Result.map_error failed) (Tools.write workspace path source)
      | Error problem, _ -> Lwt.return_error (failed problem)
      | Ok now, after -> Lwt.map (Result.map_error failed) (Tools.commit workspace [ { Tools.path; before = Some now; after } ]))
    (reached layer name)
