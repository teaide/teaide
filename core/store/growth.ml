type right =
  | Module of string * Handler.Ceiling.access
  | Call of string
  | Files of Handler.Ceiling.access
  | Commands
  | Host of string
  | Kind of Apps.App.Kind.t
  | Program of string * string
  | Reach of string
  | Reach_anywhere
  | Browser
  | Server_files

type t = Kept_or_narrowed | Grown of right * right list

let held (app : Apps.App.t) =
  let reach : Handler.Ceiling.access -> Handler.Ceiling.access list = function Reads -> [ Reads ] | Acts -> [ Reads; Acts ] in
  List.map (fun kind -> Kind kind) (fst app.kinds :: snd app.kinds)
  @ List.concat_map (fun (name, access) -> List.map (fun access -> Module (name, access)) (reach access)) app.rights.modules
  @ List.map (fun call -> Call call) app.rights.calls
  @ (match app.rights.files with No_files -> [] | Files access -> List.map (fun access -> Files access) (reach access))
  @ (match app.rights.commands with No_commands -> [] | Commands -> [ Commands ])
  @ (match app.rights.network with No_network -> [] | Hosts (first, rest) -> List.map (fun host -> Host host) (first :: rest))
  @ Option.fold ~none:[]
      ~some:(fun (server : Apps.App.Server.t) ->
        Program (Apps.App.Server.registry_name server.registry, server.package)
        :: (match server.network with Nowhere -> [] | Anywhere -> [ Reach_anywhere ] | Only (first, rest) -> List.map (fun host -> Reach host) (first :: rest))
        @ (match server.browser with No_browser -> [] | Headless_browser -> [ Browser ])
        @ match server.files with No_server_files -> [] | Own_data -> [ Server_files ])
      app.server

let shown rights =
  List.filter
    (function
      | Module (name, Reads) -> not (List.mem (Module (name, Acts)) rights)
      | Files Reads -> not (List.mem (Files Acts) rights)
      | Reach _ -> not (List.mem Reach_anywhere rights)
      | Module (_, Acts) | Files Acts | Call _ | Commands | Host _ | Kind _ | Program _ | Reach_anywhere | Browser | Server_files -> true)
    rights

let between ~before ~after =
  let had = held before in
  let covered right =
    List.mem right had
    || match right with Reach _ -> List.mem Reach_anywhere had | Module _ | Call _ | Files _ | Commands | Host _ | Kind _ | Program _ | Reach_anywhere | Browser | Server_files -> false
  in
  match shown (List.filter (fun right -> not (covered right)) (held after)) with [] -> Kept_or_narrowed | first :: rest -> Grown (first, rest)

let line = function
  | Module ("listen", _) -> "Follow feeds (listen)"
  | Module (name, Reads) -> "Read through " ^ name
  | Module (name, Acts) -> "Read and change through " ^ name ^ " (each change still asks you)"
  | Call call -> "Call " ^ call
  | Files Reads -> "Project files: read"
  | Files Acts -> "Project files: read and write"
  | Commands -> "Commands: run them"
  | Host host -> "Network: " ^ host
  | Kind kind -> "Runs as a " ^ Apps.App.Kind.to_string kind ^ " app"
  | Program (registry, package) -> "Runs " ^ package ^ " from " ^ registry ^ " on this machine, as you: TeaIDE does not sandbox it yet"
  | Reach host -> "Its server's network: " ^ host
  | Reach_anywhere -> "Its server's network: any site"
  | Browser -> "Its server drives a headless browser with a fresh profile"
  | Server_files -> "Its server keeps files in the app's own data folder"
