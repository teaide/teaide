type right =
  | Module of string * Handler.Ceiling.access
  | Call of string
  | Files of Handler.Ceiling.access
  | Commands
  | Host of string
  | Kind of Apps.App.Kind.t

type t = Kept_or_narrowed | Grown of right * right list

let held (app : Apps.App.t) =
  let reach : Handler.Ceiling.access -> Handler.Ceiling.access list = function Reads -> [ Reads ] | Acts -> [ Reads; Acts ] in
  List.map (fun kind -> Kind kind) (fst app.kinds :: snd app.kinds)
  @ List.concat_map (fun (name, access) -> List.map (fun access -> Module (name, access)) (reach access)) app.rights.modules
  @ List.map (fun call -> Call call) app.rights.calls
  @ (match app.rights.files with No_files -> [] | Files access -> List.map (fun access -> Files access) (reach access))
  @ (match app.rights.commands with No_commands -> [] | Commands -> [ Commands ])
  @ match app.rights.network with No_network -> [] | Hosts (first, rest) -> List.map (fun host -> Host host) (first :: rest)

let shown rights =
  List.filter
    (function
      | Module (name, Reads) -> not (List.mem (Module (name, Acts)) rights)
      | Files Reads -> not (List.mem (Files Acts) rights)
      | Module (_, Acts) | Files Acts | Call _ | Commands | Host _ | Kind _ -> true)
    rights

let between ~before ~after =
  let had = held before in
  match shown (List.filter (fun right -> not (List.mem right had)) (held after)) with [] -> Kept_or_narrowed | first :: rest -> Grown (first, rest)

let rights app = match shown (held app) with first :: rest -> (first, rest) | [] -> (Kind (fst app.kinds), [])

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
