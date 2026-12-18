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
  | Secret of string
  | Uses of string
  | Remote of string
  | Signs_in of string
  | People of Apps.App.people
  | Devices of Apps.App.devices

type t = Kept_or_narrowed | Grown of right * right list

let held (app : Apps.App.t) =
  let reach : Handler.Ceiling.access -> Handler.Ceiling.access list = function Reads -> [ Reads ] | Acts -> [ Reads; Acts ] in
  List.map (fun kind -> Kind kind) (fst app.kinds :: snd app.kinds)
  @ List.concat_map (fun (name, access) -> List.map (fun access -> Module (name, access)) (reach access)) app.rights.modules
  @ List.map (fun call -> Call call) app.rights.calls
  @ (match app.rights.files with No_files -> [] | Files access -> List.map (fun access -> Files access) (reach access))
  @ (match app.rights.commands with No_commands -> [] | Commands -> [ Commands ])
  @ (match app.rights.network with No_network -> [] | Hosts (first, rest) -> List.map (fun host -> Host host) (first :: rest))
  @ (match app.rights.people with No_people -> [] | See_people -> [ People See_people ] | Invite_people -> [ People See_people; People Invite_people ])
  @ (match app.rights.devices with No_devices -> [] | See_devices -> [ Devices See_devices ] | Pair_devices -> [ Devices See_devices; Devices Pair_devices ] | Reach_devices -> [ Devices See_devices; Devices Pair_devices; Devices Reach_devices ])
  @ Option.fold ~none:[]
      ~some:(fun (server : Apps.App.Server.t) ->
        match server.program with
        | Local local ->
            Program (Apps.App.Server.registry_name local.registry, local.package)
            :: (match local.network with Nowhere -> [] | Anywhere -> [ Reach_anywhere ] | Only (first, rest) -> List.map (fun host -> Reach host) (first :: rest))
            @ List.map (fun variable -> Secret variable) local.secrets
            @ List.map (fun path -> Uses path) local.uses
            @ (match local.browser with No_browser -> [] | Headless_browser -> [ Browser ])
            @ (match local.files with No_server_files -> [] | Own_data -> [ Server_files ])
        | Remote remote -> (
            Remote remote.host :: match remote.sign_in with Oauth -> [ Signs_in remote.host ] | Token variable -> [ Secret variable ] | Anonymous -> []))
      app.server

let shown rights =
  List.filter
    (function
      | Module (name, Reads) -> not (List.mem (Module (name, Acts)) rights)
      | Files Reads -> not (List.mem (Files Acts) rights)
      | Reach _ -> not (List.mem Reach_anywhere rights)
      | People See_people -> not (List.mem (People Invite_people) rights)
      | Devices See_devices -> not (List.mem (Devices Pair_devices) rights)
      | Devices Pair_devices -> not (List.mem (Devices Reach_devices) rights)
      | Module (_, Acts)
      | Files Acts
      | Call _ | Commands | Host _ | Kind _ | Program _ | Reach_anywhere | Browser | Server_files | Secret _ | Uses _ | Remote _ | Signs_in _ | People _ | Devices _ ->
          true)
    rights

let between ~before ~after =
  let had = held before in
  let covered right =
    List.mem right had
    || match right with
       | Reach _ -> List.mem Reach_anywhere had
       | Module _ | Call _ | Files _ | Commands | Host _ | Kind _ | Program _ | Reach_anywhere | Browser | Server_files | Secret _ | Uses _ | Remote _ | Signs_in _
       | People _ | Devices _ ->
           false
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
  | Secret variable -> "Asks you once for " ^ variable ^ ", kept in the app's own folder on this machine and given only to its server"
  | Uses path -> "Its server uses your own sign-in on this machine: " ^ path
  | Remote host -> "Connects to " ^ host ^ ", a server its vendor runs, as you"
  | Signs_in host -> "You sign in to " ^ host ^ " in your browser; its tokens stay in the app's own folder on this machine"
  | People (No_people | See_people) -> "See who is here in this project and where they are"
  | People Invite_people -> "Make and revoke invite links to this project as you, never with a role above yours"
  | Devices (No_devices | See_devices) -> "See the phones and tablets paired with this computer"
  | Devices Pair_devices -> "Pair a phone or tablet with this computer and unpair one, when you are its owner"
  | Devices Reach_devices -> "Let phones on this Wi-Fi reach this computer and stop them, when you are its owner"
