type output = Text | Json
type scope = { host : string option; project : string option }
type item = Goal of string | Agent of string
type recipient = To_question of string | To_agent of string | To_goal of string
type cores = End_cores | Keep_cores
type daemon = Start | Stop of cores | Status | Run | Attach
type person = Give_up | Keep_waiting
type accept_new = Yes [@name "yes"] | No [@name "no"] [@@deriving json, jsonschema] [@@compact_variants]
type trust = Known_hosts | Accept_new

let trusting = function Some Yes -> Accept_new | Some No | None -> Known_hosts

type remote = {
  target : Target.t;
  config : string option;
  home : Remote_home.t option;
  trust : trust;
  jump : Target.t list;
  env : Remote_variable.t list;
}

type consent = Ask_person | Assume_yes
type route = Direct_first | Relay_only

type login = By_name of Cloud_wire.Name.t | In_browser of Cloud_wire.Pending.way

type cloud =
  | Login of { login : login; server : Cloud_wire.Origin.t; device : Cloud_wire.Name.t option }
  | Devices of output
  | Revoke of { device : Cloud_wire.Name.t }
  | Connect of { device : Cloud_wire.Name.t; route : route }

type keeping = Keep_data | Delete_data | Ask_about_data

type app =
  | Pack of { folder : string; out : string option }
  | Keygen of { key : string option }
  | Sign of { package : string; key : string option }
  | Install of { target : string; consent : consent }
  | Update of { name : string option; consent : consent }
  | Remove of { name : Apps.App.Name.t; data : keeping }
  | Publish of { package : string; store : string; title : string option; key : string option }
  | Listed

type core = Of_project of string option | At of string
type transport = Stdio | Http

type page = Printed | In_window

type t =
  | Core of { project : string option; shell : string option; packs : string option; mode : Protocol.stack_mode; page : page }
  | Daemon of daemon
  | Open of { folder : string option; host : string option; output : output }
  | Close of { project : string; host : string option }
  | Ls of { scope : scope; output : output }
  | Run of { goal : string; scope : scope; timeout : int option; person : person; output : output }
  | Attach of { item : item; scope : scope; output : output }
  | Send of { recipient : recipient; text : string; scope : scope }
  | Logs of { item : item; scope : scope; output : output }
  | Wait of { goal : string; scope : scope; timeout : int option; output : output }
  | Stop of { item : item; scope : scope }
  | Permit of { consent : string; grant : Protocol.grant; scope : scope }
  | Threads of { worktree : string option; branch : string option; scope : scope; output : output }
  | Thread of { thread : string; scope : scope; output : output }
  | Usage of { scope : scope; output : output }
  | Sessions of { query : string option; scope : scope; output : output }
  | Rewind of { goal : string; scope : scope }
  | Remote of { remote : remote; output : output }
  | Hosts of output
  | Disconnect of { host : string }
  | Version of output
  | New_app of { name : Apps.App.Name.t; starter : Apps.Starter.t; within : string option }
  | Bundle of { out : string }
  | Mcp of { core : core; token : string option; transport : transport }
  | Bring of { link : string; project : string option; name : string option; email : string option }
  | Evidence_export of { project : string; period : Evidence.Period.t; filters : Evidence.Pack.filters; format : Evidence.Export.format; out : string }
  | Evidence_verify of { pack : string; project : string option }
  | App of app
  | Cloud of cloud
  | Help

type error =
  | Unknown_verb of string
  | Unknown_flag of { verb : string; flag : string }
  | Missing_value of string
  | Missing_argument of { verb : string; argument : string }
  | Extra_argument of string
  | Bad_value of { flag : string; value : string; expected : string }
  | Bad_id of { expected : string; given : string }

let grants = [ ("once", Protocol.Once); ("always", Protocol.Always); ("deny", Protocol.Deny); ("revoke", Protocol.Grant_revoked) ]

let usage =
  String.concat "\n"
    [
      "usage: teaide <verb> [arguments] [--json]";
      "  teaide [core] [FOLDER] [--shell DIR] [--packs DIR] [--safe] [--window]  one core in the foreground (--safe: the starter alone)";
      "  teaide                                      the start screen in a browser window (core --window)";
      "  teaide daemon start|stop [--keep-cores]|status|run|attach";
      "  teaide open [FOLDER] [--host H]               open a project, print its address";
      "  teaide close PROJECT [--host H]";
      "  teaide ls [--host H] [--project P]            projects, worktrees, goals, agents";
      "  teaide run GOAL [--project P] [--host H] [--timeout S] [--wait-person]   headless: the goal's timeline as JSON";
      "  teaide attach|logs g3|a7 [--project P] [--host H]";
      "  teaide send q12|a7|g3 TEXT [--project P] [--host H]   answer a question, or follow up an agent or a goal";
      "  teaide sessions [--query Q] [--project P] [--host H]  goals and Ask threads to go on with";
      "  teaide rewind g3 [--project P] [--host H]             take back a goal's latest follow-up";
      "  teaide wait g3 [--timeout S] [--project P] [--host H]";
      "  teaide stop g3|a7 [--project P] [--host H]";
      "  teaide permit c42 once|always|deny [--project P] [--host H]";
      "  teaide threads [--worktree W] [--branch B] [--project P] [--host H]";
      "  teaide thread ID [--project P] [--host H]";
      "  teaide usage [--project P] [--host H]";
      "  teaide remote [user@]host[:port][/path]|[user@]host:path [--ssh-config F] [--remote-home D] [--accept-new] [--jump HOST]... [--env NAME=VALUE]...";
      "  teaide new app NAME [--kind view|canvas|server|filesystem|game] [--in FOLDER]   an app's folder, loaded live";
      "  teaide evidence export --project P --from YYYY-MM-DD --to YYYY-MM-DD [--merged] [--agents] [--format json|html] --out FILE";
      "  teaide evidence verify FILE [--project P]          check a pack against the journal it cites";
      "  teaide app pack FOLDER [--out FILE.teaapp]          a deterministic package of an app's folder";
      "  teaide app keygen [--key FILE]                      your ed25519 signing key (Keychain, or a 0600 file)";
      "  teaide app sign FILE.teaapp [--key FILE]            seal a package as app.json's author";
      "  teaide app install FILE|URL|NAME [--yes]            verify, ask for its rights, install";
      "  teaide app update [NAME] [--yes]                    install newer versions; asks again when rights grow";
      "  teaide app remove NAME --keep-data|--delete-data";
      "  teaide app publish FILE.teaapp --store DIR [--title T] [--key FILE]   add a signed package to a store";
      "  teaide app list                                     the apps installed for you";
      "  teaide cloud login (--with github|google|microsoft|apple | --email WORK_EMAIL | --name NAME) --server URL [--device D]   sign in, finishing in the browser; --name only on a server started with --local-sign-in";
      "  teaide cloud devices                              the account's devices";
      "  teaide cloud revoke DEVICE                        take a device off the account";
      "  teaide cloud connect DEVICE [--relay]             a loopback port to that device's core, direct or through the relay";
      "  teaide bring LINK [--project DIR] [--name N] [--email E]   bring your own agent to the room of an invite link";
      "  teaide mcp [--project DIR | --url URL] [--token T] [--http]   TeaIDE's MCP server for an outside agent, as you or the member of T";
      "  teaide hosts | disconnect HOST | version | bundle FILE.tar";
    ]

let parse arguments =
  let verbs =
    [ "core"; "daemon"; "open"; "close"; "ls"; "run"; "attach"; "send"; "logs"; "wait"; "stop"; "permit"; "threads"; "thread"; "usage"; "sessions"; "rewind"; "remote"; "hosts"; "disconnect"; "version"; "bundle"; "bring"; "mcp"; "new"; "evidence"; "app"; "cloud"; "help" ] in
  let switches = [ "window"; "http"; "json"; "accept-new"; "keep-cores"; "wait-person"; "safe"; "merged"; "agents"; "yes"; "keep-data"; "delete-data"; "relay" ] in
  let fail error = Error (`Cli error) in
  let ( let* ) = Result.bind in
  let rec split verb (values, on, positional) = function
    | [] -> Ok (List.rev values, on, List.rev positional)
    | "--" :: rest -> Ok (List.rev values, on, List.rev_append positional rest)
    | word :: rest when String.length word > 2 && String.starts_with ~prefix:"--" word -> (
        let flag = String.sub word 2 (String.length word - 2) in
        match String.index_opt flag '=' with
        | Some at -> split verb ((String.sub flag 0 at, String.sub flag (at + 1) (String.length flag - at - 1)) :: values, on, positional) rest
        | None when List.mem flag switches -> split verb (values, flag :: on, positional) rest
        | None -> (
            match rest with
            | value :: rest -> split verb ((flag, value) :: values, on, positional) rest
            | [] -> fail (Missing_value flag)))
    | word :: _ when String.length word > 1 && word.[0] = '-' -> fail (Unknown_flag { verb; flag = word })
    | word :: rest -> split verb (values, on, word :: positional) rest
  in
  let verb, rest =
    match arguments with
    | [] -> ("core", [ "--window" ])
    | first :: rest when List.mem first verbs -> (first, rest)
    | ("-h" | "--help") :: rest -> ("help", rest)
    | rest -> ("core", rest)
  in
  let* values, on, positional = split verb ([], [], []) rest in
  let allowed known =
    match
      ( List.find_opt (fun (flag, _) -> not (List.mem flag known)) values,
        List.find_opt (fun flag -> not (List.mem flag known)) on )
    with
    | Some (flag, _), _ | None, Some flag -> fail (Unknown_flag { verb; flag = "--" ^ flag })
    | None, None -> Ok ()
  in
  let value flag = List.fold_left (fun found (name, given) -> if name = flag then Some given else found) None values in
  let every flag = List.filter_map (fun (name, given) -> if name = flag then Some given else None) values in
  let output = if List.mem "json" on then Json else Text in
  let scope = { host = value "host"; project = value "project" } in
  let scoped = [ "host"; "project"; "json" ] in
  let exactly names k =
    match (List.length positional - List.length names, positional) with
    | 0, _ -> k positional
    | more, _ when more > 0 -> fail (Extra_argument (List.nth positional (List.length names)))
    | _ -> fail (Missing_argument { verb; argument = List.nth names (List.length positional) })
  in
  let at_most_one k =
    match positional with [] -> k None | [ one ] -> k (Some one) | _ :: extra :: _ -> fail (Extra_argument extra)
  in
  let id expected prefixes given =
    let numbered prefix =
      String.length given > 1 && given.[0] = prefix && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub given 1 (String.length given - 1))
    in
    match List.find_opt (fun (prefix, _) -> numbered prefix) prefixes with
    | Some (_, make) -> Ok (make given)
    | None -> fail (Bad_id { expected; given })
  in
  let item = id "a goal (g3) or an agent (a7)" [ ('g', fun given -> Goal given); ('a', fun given -> Agent given) ] in
  let seconds =
    Option.fold ~none:(Ok None) ~some:(fun given ->
        match int_of_string_opt given with
        | Some number when number > 0 && String.for_all (function '0' .. '9' -> true | _ -> false) given -> Ok (Some number)
        | _ -> fail (Bad_value { flag = "timeout"; value = given; expected = "a whole number of seconds above 0" }))
  in
  match verb with
  | "help" -> Ok Help
  | "core" ->
      let* () = allowed [ "shell"; "packs"; "safe"; "window" ] in
      at_most_one (fun project ->
          Ok
            (Core
               {
                 project;
                 shell = value "shell";
                 packs = value "packs";
                 mode = Option.value ~default:Protocol.Full_stack (List.find_map (function "safe" -> Some Protocol.Safe_stack | _ -> None) on);
                 page = (match List.mem "window" on with true -> In_window | false -> Printed);
               }))
  | "daemon" -> (
      match positional with
      | [ "start" ] ->
          let* () = allowed [] in
          Ok (Daemon Start)
      | [ "stop" ] ->
          let* () = allowed [ "keep-cores" ] in
          Ok (Daemon (Stop (if List.mem "keep-cores" on then Keep_cores else End_cores)))
      | [ "status" ] ->
          let* () = allowed [] in
          Ok (Daemon Status)
      | [ "run" ] ->
          let* () = allowed [] in
          Ok (Daemon Run)
      | [ "attach" ] ->
          let* () = allowed [] in
          Ok (Daemon Attach)
      | [] -> fail (Missing_argument { verb; argument = "start, stop, status, run or attach" })
      | given :: [] -> fail (Bad_value { flag = "daemon"; value = given; expected = "start, stop, status, run or attach" })
      | _ :: extra :: _ -> fail (Extra_argument extra))
  | "open" ->
      let* () = allowed [ "host"; "json" ] in
      at_most_one (fun folder -> Ok (Open { folder; host = value "host"; output }))
  | "close" ->
      let* () = allowed [ "host" ] in
      exactly [ "project" ] (fun positional -> Ok (Close { project = List.hd positional; host = value "host" }))
  | "ls" ->
      let* () = allowed scoped in
      exactly [] (fun _ -> Ok (Ls { scope; output }))
  | "run" ->
      let* () = allowed ("timeout" :: "wait-person" :: scoped) in
      let* timeout = seconds (value "timeout") in
      exactly [ "goal" ] (fun positional ->
          Ok (Run { goal = List.hd positional; scope; timeout; person = (if List.mem "wait-person" on then Keep_waiting else Give_up); output }))
  | "attach" | "logs" ->
      let* () = allowed scoped in
      exactly [ "goal or agent" ] (fun positional ->
          let* item = item (List.hd positional) in
          Ok (if verb = "attach" then Attach { item; scope; output } else Logs { item; scope; output }))
  | "send" ->
      let* () = allowed [ "host"; "project" ] in
      exactly [ "question, agent or goal"; "text" ] (fun positional ->
          let* recipient =
            id "a question (q12), an agent (a7) or a goal (g3)"
              [ ('q', fun given -> To_question given); ('a', fun given -> To_agent given); ('g', fun given -> To_goal given) ]
              (List.hd positional)
          in
          Ok (Send { recipient; text = List.nth positional 1; scope }))
  | "wait" ->
      let* () = allowed ("timeout" :: scoped) in
      let* timeout = seconds (value "timeout") in
      exactly [ "goal" ] (fun positional ->
          let* goal = id "a goal (g3)" [ ('g', fun given -> given) ] (List.hd positional) in
          Ok (Wait { goal; scope; timeout; output }))
  | "stop" ->
      let* () = allowed [ "host"; "project" ] in
      exactly [ "goal or agent" ] (fun positional ->
          let* item = item (List.hd positional) in
          Ok (Stop { item; scope }))
  | "permit" ->
      let* () = allowed [ "host"; "project" ] in
      exactly [ "consent"; "once, always, deny or revoke" ] (fun positional ->
          let* consent = id "a consent (c42)" [ ('c', fun given -> given) ] (List.hd positional) in
          let given = List.nth positional 1 in
          Option.fold
            ~none:(fail (Bad_value { flag = "grant"; value = given; expected = "once, always, deny or revoke" }))
            ~some:(fun grant -> Ok (Permit { consent; grant; scope }))
            (List.assoc_opt given grants))
  | "threads" ->
      let* () = allowed ("worktree" :: "branch" :: scoped) in
      exactly [] (fun _ -> Ok (Threads { worktree = value "worktree"; branch = value "branch"; scope; output }))
  | "thread" ->
      let* () = allowed scoped in
      exactly [ "thread" ] (fun positional -> Ok (Thread { thread = List.hd positional; scope; output }))
  | "sessions" ->
      let* () = allowed ("query" :: scoped) in
      exactly [] (fun _ -> Ok (Sessions { query = value "query"; scope; output }))
  | "rewind" ->
      let* () = allowed [ "host"; "project" ] in
      exactly [ "goal" ] (fun positional ->
          let* goal = id "a goal (g3)" [ ('g', fun given -> given) ] (List.hd positional) in
          Ok (Rewind { goal; scope }))
  | "usage" ->
      let* () = allowed scoped in
      exactly [] (fun _ -> Ok (Usage { scope; output }))
  | "remote" ->
      let* () = allowed [ "ssh-config"; "remote-home"; "accept-new"; "jump"; "env"; "json" ] in
      let* jump =
        List.fold_right (fun given known -> Result.bind known (fun known -> Result.map (fun hop -> hop :: known) (Target.parse given))) (every "jump") (Ok [])
      in
      let* env =
        List.fold_right
          (fun given known ->
            Result.bind known (fun known ->
                match Remote_variable.of_assignment given with
                | Ok variable -> Ok (variable :: known)
                | Error (`Remote_variable (Remote_variable.Unsafe _)) ->
                    fail (Bad_value { flag = "env"; value = given; expected = "NAME=VALUE, the value of letters, digits and . _ / : @ % + = , -" })))
          (every "env") (Ok [])
      in
      let* home =
        Option.fold ~none:(Ok None)
          ~some:(fun given ->
            match Remote_home.parse given with
            | Ok home -> Ok (Some home)
            | Error (`Remote_home (Remote_home.Unsafe _)) -> fail (Bad_value { flag = "remote-home"; value = given; expected = "a folder of letters, digits, . _ / and -" }))
          (value "remote-home")
      in
      exactly [ "destination" ] (fun positional ->
          let* target = Target.parse (List.hd positional) in
          Ok
            (Remote
               {
                 remote =
                   {
                     target;
                     config = value "ssh-config";
                     home;
                     trust = (if List.mem "accept-new" on then Accept_new else Known_hosts);
                     jump;
                     env;
                   };
                 output;
               }))
  | "hosts" ->
      let* () = allowed [ "json" ] in
      exactly [] (fun _ -> Ok (Hosts output))
  | "disconnect" ->
      let* () = allowed [] in
      exactly [ "host" ] (fun positional -> Ok (Disconnect { host = List.hd positional }))
  | "version" ->
      let* () = allowed [ "json" ] in
      exactly [] (fun _ -> Ok (Version output))
  | "bundle" ->
      let* () = allowed [] in
      exactly [ "file" ] (fun positional -> Ok (Bundle { out = List.hd positional }))
  | "mcp" -> (
      let* () = allowed [ "project"; "url"; "token"; "http" ] in
      let transport = match List.mem "http" on with true -> Http | false -> Stdio in
      exactly [] @@ fun _ ->
      match (value "project", value "url") with
      | Some project, Some _ -> fail (Bad_value { flag = "url"; value = project; expected = "either --project or --url, not both" })
      | None, Some url -> Ok (Mcp { core = At url; token = value "token"; transport })
      | project, None -> Ok (Mcp { core = Of_project project; token = value "token"; transport }))
  | "bring" ->
      let* () = allowed [ "project"; "name"; "email" ] in
      exactly [ "link" ] (fun positional -> Ok (Bring { link = List.hd positional; project = value "project"; name = value "name"; email = value "email" }))
  | "new" -> (
      let* () = allowed [ "kind"; "in" ] in
      let kind = Option.value ~default:"view" (value "kind") in
      match (positional, Apps.Starter.of_string kind) with
      | [ "app"; name ], Some starter ->
          Option.fold
            ~none:(fail (Bad_value { flag = "name"; value = name; expected = "lowercase words joined by hyphens, such as star-field" }))
            ~some:(fun name -> Ok (New_app { name; starter; within = value "in" }))
            (Apps.App.Name.of_string name)
      | [ "app"; _ ], None ->
          fail (Bad_value { flag = "kind"; value = kind; expected = String.concat ", " (List.map Apps.Starter.to_string Apps.Starter.all) })
      | [ "app" ], _ -> fail (Missing_argument { verb; argument = "name" })
      | [], _ -> fail (Missing_argument { verb; argument = "app" })
      | _ :: _, _ -> fail (Bad_value { flag = "new"; value = String.concat " " positional; expected = "app NAME" }))
  | "evidence" -> (
      match positional with
      | [ "export" ] -> (
          let* () = allowed [ "project"; "from"; "to"; "format"; "out"; "merged"; "agents" ] in
          let required flag = Option.fold ~none:(fail (Missing_value flag)) ~some:(fun given -> Ok given) (value flag) in
          let day flag =
            let* given = required flag in
            Option.fold ~none:(fail (Bad_value { flag; value = given; expected = "a day written YYYY-MM-DD" })) ~some:(fun day -> Ok day) (Evidence.Day.of_string given)
          in
          let* project = required "project" in
          let* from = day "from" in
          let* until = day "to" in
          let* out = required "out" in
          let* format =
            match (value "format", Filename.extension out) with
            | Some "json", _ -> Ok Evidence.Export.Json
            | Some "html", _ -> Ok Evidence.Export.Html
            | Some given, _ -> fail (Bad_value { flag = "format"; value = given; expected = "json or html" })
            | None, (".html" | ".htm") -> Ok Evidence.Export.Html
            | None, _ -> Ok Evidence.Export.Json
          in
          match Evidence.Period.make ~from ~until with
          | Error (`Period error) -> fail (Bad_value { flag = "to"; value = Evidence.Day.to_string until; expected = Evidence.Period.explained error })
          | Ok period ->
              Ok
                (Evidence_export
                   {
                     project;
                     period;
                     filters =
                       {
                         authors = (match List.mem "agents" on with true -> Agents_only | false -> Any_author);
                         standing = (match List.mem "merged" on with true -> Merged_only | false -> Any_standing);
                       };
                     format;
                     out;
                   }))
      | [ "verify"; pack ] ->
          let* () = allowed [ "project" ] in
          Ok (Evidence_verify { pack; project = value "project" })
      | [ "verify" ] -> fail (Missing_argument { verb; argument = "pack" })
      | [] -> fail (Missing_argument { verb; argument = "export or verify" })
      | _ :: _ -> fail (Bad_value { flag = "evidence"; value = String.concat " " positional; expected = "export or verify FILE" }))
  | "app" -> (
      let consent = match List.mem "yes" on with true -> Assume_yes | false -> Ask_person in
      match positional with
      | [ "pack"; folder ] ->
          let* () = allowed [ "out" ] in
          Ok (App (Pack { folder; out = value "out" }))
      | [ "keygen" ] ->
          let* () = allowed [ "key" ] in
          Ok (App (Keygen { key = value "key" }))
      | [ "sign"; package ] ->
          let* () = allowed [ "key" ] in
          Ok (App (Sign { package; key = value "key" }))
      | [ "install"; target ] ->
          let* () = allowed [ "yes" ] in
          Ok (App (Install { target; consent }))
      | [ "update" ] | [ "update"; _ ] ->
          let* () = allowed [ "yes" ] in
          Ok (App (Update { name = List.nth_opt positional 1; consent }))
      | [ "remove"; name ] -> (
          let* () = allowed [ "keep-data"; "delete-data" ] in
          match (Apps.App.Name.of_string name, List.mem "keep-data" on, List.mem "delete-data" on) with
          | None, _, _ -> fail (Bad_value { flag = "name"; value = name; expected = "an installed app's name, such as snake" })
          | Some _, true, true -> fail (Bad_value { flag = "keep-data"; value = "--delete-data"; expected = "one of --keep-data and --delete-data" })
          | Some name, true, false -> Ok (App (Remove { name; data = Keep_data }))
          | Some name, false, true -> Ok (App (Remove { name; data = Delete_data }))
          | Some name, false, false -> Ok (App (Remove { name; data = Ask_about_data })))
      | [ "publish"; package ] -> (
          let* () = allowed [ "store"; "title"; "key" ] in
          match value "store" with
          | None -> fail (Missing_value "store")
          | Some store -> Ok (App (Publish { package; store; title = value "title"; key = value "key" })))
      | [ "list" ] ->
          let* () = allowed [] in
          Ok (App Listed)
      | [] -> fail (Missing_argument { verb; argument = "pack, keygen, sign, install, update, remove, publish or list" })
      | _ :: _ -> fail (Bad_value { flag = "app"; value = String.concat " " positional; expected = "pack FOLDER, keygen, sign FILE, install TARGET, update [NAME], remove NAME, publish FILE or list" }))
  | "cloud" -> (
      let named flag given =
        Option.fold ~none:(fail (Bad_value { flag; value = given; expected = "a name of 1 to 64 bytes, no control characters" })) ~some:(fun name -> Ok name)
          (Cloud_wire.Name.of_string given)
      in
      match positional with
      | [ "login" ] -> (
          let* () = allowed [ "name"; "with"; "email"; "server"; "device" ] in
          match ((value "name", value "with", value "email"), value "server") with
          | (None, None, None), _ -> fail (Missing_value "with")
          | _, None -> fail (Missing_value "server")
          | (Some _, Some _, _ | Some _, _, Some _ | _, Some _, Some _), _ -> fail (Bad_value { flag = "with"; value = "several"; expected = "one of --with, --email or --name" })
          | given, Some server ->
              let* login =
                match given with
                | Some name, _, _ -> Result.map (fun name -> By_name name) (named "name" name)
                | _, Some word, _ ->
                    Option.fold ~none:(fail (Bad_value { flag = "with"; value = word; expected = "github, google, microsoft or apple" }))
                      ~some:(fun provider -> Ok (In_browser (With provider))) (Cloud_wire.Provider.of_string word)
                | _, _, Some text ->
                    Option.fold ~none:(fail (Bad_value { flag = "email"; value = text; expected = "a work email address" }))
                      ~some:(fun email -> Ok (In_browser (At_work email))) (Cloud_wire.Email.of_string text)
                | None, None, None -> fail (Missing_value "with")
              in
              let* server =
                Option.fold
                  ~none:(fail (Bad_value { flag = "server"; value = server; expected = "an origin such as http://127.0.0.1:8790" }))
                  ~some:(fun server -> Ok server) (Cloud_wire.Origin.of_string server)
              in
              let* device = Option.fold ~none:(Ok None) ~some:(fun given -> Result.map Option.some (named "device" given)) (value "device") in
              Ok (Cloud (Login { login; server; device })))
      | [ "devices" ] ->
          let* () = allowed [ "json" ] in
          Ok (Cloud (Devices output))
      | [ "revoke"; device ] ->
          let* () = allowed [] in
          let* device = named "device" device in
          Ok (Cloud (Revoke { device }))
      | [ "connect"; device ] ->
          let* () = allowed [ "relay" ] in
          let* device = named "device" device in
          Ok (Cloud (Connect { device; route = (match List.mem "relay" on with true -> Relay_only | false -> Direct_first) }))
      | [] -> fail (Missing_argument { verb; argument = "login, devices, revoke or connect" })
      | _ :: _ -> fail (Bad_value { flag = "cloud"; value = String.concat " " positional; expected = "login, devices, revoke DEVICE or connect DEVICE" }))
  | other -> fail (Unknown_verb other)

let arguments t =
  let given flag = Option.fold ~none:[] ~some:(fun value -> [ "--" ^ flag; value ]) in
  let json = function Json -> [ "--json" ] | Text -> [] in
  let scope { host; project } = given "host" host @ given "project" project in
  let item = function Goal id | Agent id -> id in
  let line verb flags positional =
    (verb :: flags) @ if List.exists (fun word -> String.starts_with ~prefix:"-" word) positional then "--" :: positional else positional
  in
  match t with
  | Help -> [ "help" ]
  | Core { project; shell; packs; mode; page } ->
      line "core"
        (given "shell" shell @ given "packs" packs
        @ (match mode with Protocol.Safe_stack -> [ "--safe" ] | Full_stack -> [])
        @ match page with In_window -> [ "--window" ] | Printed -> [])
        (Option.to_list project)
  | Daemon Start -> [ "daemon"; "start" ]
  | Daemon (Stop End_cores) -> [ "daemon"; "stop" ]
  | Daemon (Stop Keep_cores) -> [ "daemon"; "stop"; "--keep-cores" ]
  | Daemon Status -> [ "daemon"; "status" ]
  | Daemon Run -> [ "daemon"; "run" ]
  | Daemon Attach -> [ "daemon"; "attach" ]
  | Open { folder; host; output } -> line "open" (given "host" host @ json output) (Option.to_list folder)
  | Close { project; host } -> line "close" (given "host" host) [ project ]
  | Ls { scope = where; output } -> line "ls" (scope where @ json output) []
  | Run { goal; scope = where; timeout; person; output } ->
      line "run"
        (scope where
        @ given "timeout" (Option.map string_of_int timeout)
        @ (match person with Keep_waiting -> [ "--wait-person" ] | Give_up -> [])
        @ json output)
        [ goal ]
  | Attach { item = which; scope = where; output } -> line "attach" (scope where @ json output) [ item which ]
  | Logs { item = which; scope = where; output } -> line "logs" (scope where @ json output) [ item which ]
  | Send { recipient; text; scope = where } ->
      line "send" (scope where) [ (match recipient with To_question id | To_agent id | To_goal id -> id); text ]
  | Wait { goal; scope = where; timeout; output } ->
      line "wait" (scope where @ given "timeout" (Option.map string_of_int timeout) @ json output) [ goal ]
  | Stop { item = which; scope = where } -> line "stop" (scope where) [ item which ]
  | Permit { consent; grant; scope = where } ->
      line "permit" (scope where) [ consent; fst (List.find (fun (_, known) -> known = grant) grants) ]
  | Threads { worktree; branch; scope = where; output } ->
      line "threads" (given "worktree" worktree @ given "branch" branch @ scope where @ json output) []
  | Thread { thread; scope = where; output } -> line "thread" (scope where @ json output) [ thread ]
  | Usage { scope = where; output } -> line "usage" (scope where @ json output) []
  | Sessions { query; scope = where; output } -> line "sessions" (given "query" query @ scope where @ json output) []
  | Rewind { goal; scope = where } -> line "rewind" (scope where) [ goal ]
  | Remote { remote; output } ->
      line "remote"
        (given "ssh-config" remote.config
        @ given "remote-home" (Option.map Remote_home.to_string remote.home)
        @ (match remote.trust with Accept_new -> [ "--accept-new" ] | Known_hosts -> [])
        @ List.concat_map (fun hop -> [ "--jump"; Target.to_string hop ]) remote.jump
        @ List.concat_map (fun variable -> [ "--env"; Remote_variable.name variable ^ "=" ^ Remote_variable.value variable ]) remote.env
        @ json output)
        [ Target.to_string remote.target ]
  | Hosts output -> "hosts" :: json output
  | Disconnect { host } -> line "disconnect" [] [ host ]
  | Version output -> "version" :: json output
  | Bundle { out } -> line "bundle" [] [ out ]
  | Mcp { core; token; transport } ->
      line "mcp"
        ((match core with Of_project project -> given "project" project | At url -> [ "--url"; url ])
        @ given "token" token
        @ match transport with Http -> [ "--http" ] | Stdio -> [])
        []
  | Bring { link; project; name; email } -> line "bring" (given "project" project @ given "name" name @ given "email" email) [ link ]
  | Evidence_export { project; period; filters; format; out } ->
      line "evidence"
        ([ "--project"; project; "--from"; Evidence.Day.to_string period.from; "--to"; Evidence.Day.to_string period.until ]
        @ (match filters.standing with Merged_only -> [ "--merged" ] | Any_standing -> [])
        @ (match filters.authors with Agents_only -> [ "--agents" ] | Any_author -> [])
        @ [ "--format"; (match format with Json -> "json" | Html -> "html"); "--out"; out ])
        [ "export" ]
  | Evidence_verify { pack; project } -> line "evidence" (given "project" project) [ "verify"; pack ]
  | New_app { name; starter; within } -> line "new" ([ "--kind"; Apps.Starter.to_string starter ] @ given "in" within) [ "app"; Apps.App.Name.to_string name ]
  | App verb -> (
      let yes = function Assume_yes -> [ "--yes" ] | Ask_person -> [] in
      match verb with
      | Pack { folder; out } -> line "app" (given "out" out) [ "pack"; folder ]
      | Keygen { key } -> line "app" (given "key" key) [ "keygen" ]
      | Sign { package; key } -> line "app" (given "key" key) [ "sign"; package ]
      | Install { target; consent } -> line "app" (yes consent) [ "install"; target ]
      | Update { name; consent } -> line "app" (yes consent) ("update" :: Option.to_list name)
      | Remove { name; data } ->
          line "app" (match data with Keep_data -> [ "--keep-data" ] | Delete_data -> [ "--delete-data" ] | Ask_about_data -> []) [ "remove"; Apps.App.Name.to_string name ]
      | Publish { package; store; title; key } -> line "app" ([ "--store"; store ] @ given "title" title @ given "key" key) [ "publish"; package ]
      | Listed -> line "app" [] [ "list" ])
  | Cloud verb -> (
      match verb with
      | Login { login; server; device } ->
          line "cloud"
            ((match login with
             | By_name name -> [ "--name"; Cloud_wire.Name.to_string name ]
             | In_browser (With provider) -> [ "--with"; Cloud_wire.Provider.to_string provider ]
             | In_browser (At_work email) -> [ "--email"; Cloud_wire.Email.to_string email ])
            @ [ "--server"; Cloud_wire.Origin.to_string server ]
            @ given "device" (Option.map Cloud_wire.Name.to_string device))
            [ "login" ]
      | Devices output -> line "cloud" (json output) [ "devices" ]
      | Revoke { device } -> line "cloud" [] [ "revoke"; Cloud_wire.Name.to_string device ]
      | Connect { device; route } -> line "cloud" (match route with Relay_only -> [ "--relay" ] | Direct_first -> []) [ "connect"; Cloud_wire.Name.to_string device ])

let json_of_error error =
  Fault.json
    (match error with
    | Unknown_verb verb -> { (Fault.coded "unknown_verb") with verb = Some verb }
    | Unknown_flag { verb; flag } -> { (Fault.coded "unknown_flag") with verb = Some verb; flag = Some flag }
    | Missing_value flag -> { (Fault.coded "missing_value") with flag = Some flag }
    | Missing_argument { verb; argument } -> { (Fault.coded "missing_argument") with verb = Some verb; argument = Some argument }
    | Extra_argument given -> { (Fault.coded "extra_argument") with argument = Some given }
    | Bad_value { flag; value; expected } -> { (Fault.coded "bad_value") with flag = Some flag; value = Some value; expected = Some expected }
    | Bad_id { expected; given } -> { (Fault.coded "bad_id") with expected = Some expected; given = Some given })
