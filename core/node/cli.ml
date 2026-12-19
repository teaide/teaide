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

module Verb = struct
  type t =
    | Core [@name "core"]
    | Daemon [@name "daemon"]
    | Open [@name "open"]
    | Close [@name "close"]
    | Ls [@name "ls"]
    | Run [@name "run"]
    | Attach [@name "attach"]
    | Send [@name "send"]
    | Logs [@name "logs"]
    | Wait [@name "wait"]
    | Stop [@name "stop"]
    | Permit [@name "permit"]
    | Threads [@name "threads"]
    | Thread [@name "thread"]
    | Usage [@name "usage"]
    | Sessions [@name "sessions"]
    | Rewind [@name "rewind"]
    | Remote [@name "remote"]
    | Hosts [@name "hosts"]
    | Disconnect [@name "disconnect"]
    | Version [@name "version"]
    | Bundle [@name "bundle"]
    | Bring [@name "bring"]
    | Mcp [@name "mcp"]
    | New [@name "new"]
    | Evidence [@name "evidence"]
    | App [@name "app"]
    | Cloud [@name "cloud"]
    | Help [@name "help"]
  [@@deriving json] [@@compact_variants]
end

(** A flag's name, without its two dashes. *)
module Flag = struct
  type t =
    | Window [@name "window"]
    | Http [@name "http"]
    | Json [@name "json"]
    | Accept_new [@name "accept-new"]
    | Keep_cores [@name "keep-cores"]
    | Wait_person [@name "wait-person"]
    | Safe [@name "safe"]
    | Merged [@name "merged"]
    | Agents [@name "agents"]
    | Yes [@name "yes"]
    | Keep_data [@name "keep-data"]
    | Delete_data [@name "delete-data"]
    | Relay [@name "relay"]
    | Host [@name "host"]
    | Project [@name "project"]
    | Shell [@name "shell"]
    | Packs [@name "packs"]
    | Timeout [@name "timeout"]
    | Worktree [@name "worktree"]
    | Branch [@name "branch"]
    | Query [@name "query"]
    | Ssh_config [@name "ssh-config"]
    | Remote_home [@name "remote-home"]
    | Jump [@name "jump"]
    | Env [@name "env"]
    | Url [@name "url"]
    | Token [@name "token"]
    | Name [@name "name"]
    | Email [@name "email"]
    | Kind [@name "kind"]
    | In [@name "in"]
    | From [@name "from"]
    | To [@name "to"]
    | Format [@name "format"]
    | Out [@name "out"]
    | Key [@name "key"]
    | Store [@name "store"]
    | Title [@name "title"]
    | With [@name "with"]
    | Server [@name "server"]
    | Device [@name "device"]
  [@@deriving json] [@@compact_variants]

end

(** The word after [teaide daemon]. *)
module Daemon_verb = struct
  type t = Start [@name "start"] | Stop [@name "stop"] | Status [@name "status"] | Run [@name "run"] | Attach [@name "attach"]
  [@@deriving json] [@@compact_variants]
end

(** What [teaide new] makes. *)
module Made = struct
  type t = App [@name "app"] [@@deriving json] [@@compact_variants]
end

(** The word after [teaide evidence]. *)
module Evidence_verb = struct
  type t = Export [@name "export"] | Verify [@name "verify"] [@@deriving json] [@@compact_variants]
end

(** The extensions of a file that [evidence export] writes as HTML when no format is named. *)
module Html_extension = struct
  type t = Html [@name ".html"] | Htm [@name ".htm"] [@@deriving json] [@@compact_variants]
end

(** The word after [teaide app]. *)
module App_verb = struct
  type t =
    | Pack [@name "pack"]
    | Keygen [@name "keygen"]
    | Sign [@name "sign"]
    | Install [@name "install"]
    | Update [@name "update"]
    | Remove [@name "remove"]
    | Publish [@name "publish"]
    | List [@name "list"]
  [@@deriving json] [@@compact_variants]
end

(** The word after [teaide cloud]. *)
module Cloud_verb = struct
  type t = Login [@name "login"] | Devices [@name "devices"] | Revoke [@name "revoke"] | Connect [@name "connect"] [@@deriving json] [@@compact_variants]
end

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
  let said = Derived.Word.said Verb.to_json in
  let flagged = Derived.Word.said Flag.to_json in
  let fail error = Error (`Cli error) in
  let ( let* ) = Result.bind in
  let rec split verb (values, on, positional) = function
    | [] -> Ok (List.rev values, on, List.rev positional)
    | "--" :: rest -> Ok (List.rev values, on, List.rev_append positional rest)
    | word :: rest when String.length word > 2 && String.starts_with ~prefix:"--" word -> (
        let written = String.sub word 2 (String.length word - 2) in
        let name, given =
          Option.fold ~none:(written, None)
            ~some:(fun at -> (String.sub written 0 at, Some (String.sub written (at + 1) (String.length written - at - 1))))
            (String.index_opt written '=')
        in
        match (Derived.Word.read Flag.of_json name, given) with
        | None, _ -> fail (Unknown_flag { verb = said verb; flag = "--" ^ name })
        | Some flag, Some value -> split verb ((flag, value) :: values, on, positional) rest
        | Some ((Window | Http | Json | Accept_new | Keep_cores | Wait_person | Safe | Merged | Agents | Yes | Keep_data | Delete_data | Relay) as flag), None ->
            split verb (values, flag :: on, positional) rest
        | ( Some
              (( Host | Project | Shell | Packs | Timeout | Worktree | Branch | Query | Ssh_config | Remote_home | Jump | Env | Url | Token | Name | Email | Kind | In
               | From | To | Format | Out | Key | Store | Title | With | Server | Device ) as flag),
            None ) -> (
            match rest with value :: rest -> split verb ((flag, value) :: values, on, positional) rest | [] -> fail (Missing_value name)))
    | word :: _ when String.length word > 1 && word.[0] = '-' -> fail (Unknown_flag { verb = said verb; flag = word })
    | word :: rest -> split verb (values, on, word :: positional) rest
  in
  let verb, rest =
    match arguments with
    | [] -> (Verb.Core, [ "--" ^ flagged Window ])
    | ("-h" | "--help") :: rest -> (Help, rest)
    | first :: rest -> Option.fold ~none:(Verb.Core, arguments) ~some:(fun verb -> (verb, rest)) (Derived.Word.read Verb.of_json first)
  in
  let* values, on, positional = split verb ([], [], []) rest in
  let allowed (known : Flag.t list) =
    Option.fold ~none:(Ok ())
      ~some:(fun flag -> fail (Unknown_flag { verb = said verb; flag = "--" ^ flagged flag }))
      (List.find_opt (fun flag -> not (List.mem flag known)) (List.map fst values @ on))
  in
  let value flag = List.fold_left (fun found (name, given) -> if name = flag then Some given else found) None values in
  let every flag = List.filter_map (fun (name, given) -> if name = flag then Some given else None) values in
  let output = if List.mem Flag.Json on then Json else Text in
  let scope = { host = value Flag.Host; project = value Project } in
  let scoped = [ Flag.Host; Project; Json ] in
  let exactly names k =
    match (List.length positional - List.length names, positional) with
    | 0, _ -> k positional
    | more, _ when more > 0 -> fail (Extra_argument (List.nth positional (List.length names)))
    | _ -> fail (Missing_argument { verb = said verb; argument = List.nth names (List.length positional) })
  in
  let at_most_one k =
    match positional with [] -> k None | [ one ] -> k (Some one) | _ :: extra :: _ -> fail (Extra_argument extra)
  in
  let sub of_json =
    match positional with
    | [] -> `Nothing
    | first :: rest -> Option.fold ~none:`Other ~some:(fun word -> `Said (word, rest)) (Derived.Word.read of_json first)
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
  let watched made =
    let* () = allowed scoped in
    exactly [ "goal or agent" ] (fun positional -> Result.map made (item (List.hd positional)))
  in
  let seconds =
    Option.fold ~none:(Ok None) ~some:(fun given ->
        match int_of_string_opt given with
        | Some number when number > 0 && String.for_all (function '0' .. '9' -> true | _ -> false) given -> Ok (Some number)
        | _ -> fail (Bad_value { flag = flagged Timeout; value = given; expected = "a whole number of seconds above 0" }))
  in
  match verb with
  | Help -> Ok Help
  | Core ->
      let* () = allowed [ Shell; Packs; Safe; Window ] in
      at_most_one (fun project ->
          Ok
            (Core
               {
                 project;
                 shell = value Shell;
                 packs = value Packs;
                 mode = (match List.mem Flag.Safe on with true -> Protocol.Safe_stack | false -> Full_stack);
                 page = (match List.mem Flag.Window on with true -> In_window | false -> Printed);
               }))
  | Daemon -> (
      let expected = "start, stop, status, run or attach" in
      match sub Daemon_verb.of_json with
      | `Said (Start, []) ->
          let* () = allowed [] in
          Ok (Daemon Start)
      | `Said (Stop, []) ->
          let* () = allowed [ Keep_cores ] in
          Ok (Daemon (Stop (if List.mem Flag.Keep_cores on then Keep_cores else End_cores)))
      | `Said (Status, []) ->
          let* () = allowed [] in
          Ok (Daemon Status)
      | `Said (Run, []) ->
          let* () = allowed [] in
          Ok (Daemon Run)
      | `Said (Attach, []) ->
          let* () = allowed [] in
          Ok (Daemon Attach)
      | `Nothing -> fail (Missing_argument { verb = said verb; argument = expected })
      | `Said (_, extra :: _) -> fail (Extra_argument extra)
      | `Other -> (
          match positional with
          | [ given ] -> fail (Bad_value { flag = said verb; value = given; expected })
          | _ :: extra :: _ -> fail (Extra_argument extra)
          | [] -> fail (Missing_argument { verb = said verb; argument = expected })))
  | Open ->
      let* () = allowed [ Host; Json ] in
      at_most_one (fun folder -> Ok (Open { folder; host = value Host; output }))
  | Close ->
      let* () = allowed [ Host ] in
      exactly [ "project" ] (fun positional -> Ok (Close { project = List.hd positional; host = value Host }))
  | Ls ->
      let* () = allowed scoped in
      exactly [] (fun _ -> Ok (Ls { scope; output }))
  | Run ->
      let* () = allowed (Timeout :: Wait_person :: scoped) in
      let* timeout = seconds (value Timeout) in
      exactly [ "goal" ] (fun positional ->
          Ok (Run { goal = List.hd positional; scope; timeout; person = (if List.mem Flag.Wait_person on then Keep_waiting else Give_up); output }))
  | Attach -> watched (fun item -> Attach { item; scope; output })
  | Logs -> watched (fun item -> Logs { item; scope; output })
  | Send ->
      let* () = allowed [ Host; Project ] in
      exactly [ "question, agent or goal"; "text" ] (fun positional ->
          let* recipient =
            id "a question (q12), an agent (a7) or a goal (g3)"
              [ ('q', fun given -> To_question given); ('a', fun given -> To_agent given); ('g', fun given -> To_goal given) ]
              (List.hd positional)
          in
          Ok (Send { recipient; text = List.nth positional 1; scope }))
  | Wait ->
      let* () = allowed (Timeout :: scoped) in
      let* timeout = seconds (value Timeout) in
      exactly [ "goal" ] (fun positional ->
          let* goal = id "a goal (g3)" [ ('g', fun given -> given) ] (List.hd positional) in
          Ok (Wait { goal; scope; timeout; output }))
  | Stop ->
      let* () = allowed [ Host; Project ] in
      exactly [ "goal or agent" ] (fun positional ->
          let* item = item (List.hd positional) in
          Ok (Stop { item; scope }))
  | Permit ->
      let* () = allowed [ Host; Project ] in
      exactly [ "consent"; "once, always, deny or revoke" ] (fun positional ->
          let* consent = id "a consent (c42)" [ ('c', fun given -> given) ] (List.hd positional) in
          let given = List.nth positional 1 in
          Option.fold
            ~none:(fail (Bad_value { flag = "grant"; value = given; expected = "once, always, deny or revoke" }))
            ~some:(fun grant -> Ok (Permit { consent; grant; scope }))
            (List.assoc_opt given grants))
  | Threads ->
      let* () = allowed (Worktree :: Branch :: scoped) in
      exactly [] (fun _ -> Ok (Threads { worktree = value Worktree; branch = value Branch; scope; output }))
  | Thread ->
      let* () = allowed scoped in
      exactly [ "thread" ] (fun positional -> Ok (Thread { thread = List.hd positional; scope; output }))
  | Sessions ->
      let* () = allowed (Query :: scoped) in
      exactly [] (fun _ -> Ok (Sessions { query = value Query; scope; output }))
  | Rewind ->
      let* () = allowed [ Host; Project ] in
      exactly [ "goal" ] (fun positional ->
          let* goal = id "a goal (g3)" [ ('g', fun given -> given) ] (List.hd positional) in
          Ok (Rewind { goal; scope }))
  | Usage ->
      let* () = allowed scoped in
      exactly [] (fun _ -> Ok (Usage { scope; output }))
  | Remote ->
      let* () = allowed [ Ssh_config; Remote_home; Accept_new; Jump; Env; Json ] in
      let* jump =
        List.fold_right (fun given known -> Result.bind known (fun known -> Result.map (fun hop -> hop :: known) (Target.parse given))) (every Flag.Jump) (Ok [])
      in
      let* env =
        List.fold_right
          (fun given known ->
            Result.bind known (fun known ->
                match Remote_variable.of_assignment given with
                | Ok variable -> Ok (variable :: known)
                | Error (`Remote_variable (Remote_variable.Unsafe _)) ->
                    fail (Bad_value { flag = flagged Env; value = given; expected = "NAME=VALUE, the value of letters, digits and . _ / : @ % + = , -" })))
          (every Flag.Env) (Ok [])
      in
      let* home =
        Option.fold ~none:(Ok None)
          ~some:(fun given ->
            match Remote_home.parse given with
            | Ok home -> Ok (Some home)
            | Error (`Remote_home (Remote_home.Unsafe _)) ->
                fail (Bad_value { flag = flagged Remote_home; value = given; expected = "a folder of letters, digits, . _ / and -" }))
          (value Remote_home)
      in
      exactly [ "destination" ] (fun positional ->
          let* target = Target.parse (List.hd positional) in
          Ok
            (Remote
               {
                 remote =
                   {
                     target;
                     config = value Ssh_config;
                     home;
                     trust = (if List.mem Flag.Accept_new on then Accept_new else Known_hosts);
                     jump;
                     env;
                   };
                 output;
               }))
  | Hosts ->
      let* () = allowed [ Json ] in
      exactly [] (fun _ -> Ok (Hosts output))
  | Disconnect ->
      let* () = allowed [] in
      exactly [ "host" ] (fun positional -> Ok (Disconnect { host = List.hd positional }))
  | Version ->
      let* () = allowed [ Json ] in
      exactly [] (fun _ -> Ok (Version output))
  | Bundle ->
      let* () = allowed [] in
      exactly [ "file" ] (fun positional -> Ok (Bundle { out = List.hd positional }))
  | Mcp -> (
      let* () = allowed [ Project; Url; Token; Http ] in
      let transport = match List.mem Flag.Http on with true -> Http | false -> Stdio in
      exactly [] @@ fun _ ->
      match (value Project, value Url) with
      | Some project, Some _ -> fail (Bad_value { flag = flagged Url; value = project; expected = "either --project or --url, not both" })
      | None, Some url -> Ok (Mcp { core = At url; token = value Token; transport })
      | project, None -> Ok (Mcp { core = Of_project project; token = value Token; transport }))
  | Bring ->
      let* () = allowed [ Project; Name; Email ] in
      exactly [ "link" ] (fun positional -> Ok (Bring { link = List.hd positional; project = value Project; name = value Name; email = value Email }))
  | New -> (
      let* () = allowed [ Kind; In ] in
      let kind = Option.value ~default:(Apps.Starter.to_string View) (value Kind) in
      match (sub Made.of_json, Apps.Starter.of_string kind) with
      | (`Said (App, [ name ])), Some starter ->
          Option.fold
            ~none:(fail (Bad_value { flag = flagged Name; value = name; expected = "lowercase words joined by hyphens, such as star-field" }))
            ~some:(fun name -> Ok (New_app { name; starter; within = value In }))
            (Apps.App.Name.of_string name)
      | `Said (App, [ _ ]), None ->
          fail (Bad_value { flag = flagged Kind; value = kind; expected = String.concat ", " (List.map Apps.Starter.to_string Apps.Starter.all) })
      | `Said (App, []), _ -> fail (Missing_argument { verb = said verb; argument = "name" })
      | `Nothing, _ -> fail (Missing_argument { verb = said verb; argument = Derived.Word.said Made.to_json App })
      | `Said (App, _ :: _ :: _), _ | `Other, _ -> fail (Bad_value { flag = said verb; value = String.concat " " positional; expected = "app NAME" }))
  | Evidence -> (
      match sub Evidence_verb.of_json with
      | `Said (Export, []) -> (
          let* () = allowed [ Project; From; To; Format; Out; Merged; Agents ] in
          let required flag = Option.fold ~none:(fail (Missing_value (flagged flag))) ~some:(fun given -> Ok given) (value flag) in
          let day flag =
            let* given = required flag in
            Option.fold
              ~none:(fail (Bad_value { flag = flagged flag; value = given; expected = "a day written YYYY-MM-DD" }))
              ~some:(fun day -> Ok day) (Evidence.Day.of_string given)
          in
          let* project = required Project in
          let* from = day From in
          let* until = day To in
          let* out = required Out in
          let* format =
            match value Format with
            | Some given ->
                Option.fold
                  ~none:(fail (Bad_value { flag = flagged Format; value = given; expected = "json or html" }))
                  ~some:(fun format -> Ok format) (Derived.Word.read Evidence.Export.format_of_json given)
            | None ->
                Ok
                  (Option.fold ~none:Evidence.Export.Json
                     ~some:(fun (Html_extension.Html | Htm) -> Evidence.Export.Html)
                     (Derived.Word.read Html_extension.of_json (Filename.extension out)))
          in
          match Evidence.Period.make ~from ~until with
          | Error (`Period error) -> fail (Bad_value { flag = flagged To; value = Evidence.Day.to_string until; expected = Evidence.Period.explained error })
          | Ok period ->
              Ok
                (Evidence_export
                   {
                     project;
                     period;
                     filters =
                       {
                         authors = (match List.mem Flag.Agents on with true -> Agents_only | false -> Any_author);
                         standing = (match List.mem Flag.Merged on with true -> Merged_only | false -> Any_standing);
                       };
                     format;
                     out;
                   }))
      | `Said (Verify, [ pack ]) ->
          let* () = allowed [ Project ] in
          Ok (Evidence_verify { pack; project = value Project })
      | `Said (Verify, []) -> fail (Missing_argument { verb = said verb; argument = "pack" })
      | `Nothing -> fail (Missing_argument { verb = said verb; argument = "export or verify" })
      | _ -> fail (Bad_value { flag = said verb; value = String.concat " " positional; expected = "export or verify FILE" }))
  | App -> (
      let consent = match List.mem Flag.Yes on with true -> Assume_yes | false -> Ask_person in
      match sub App_verb.of_json with
      | `Said (Pack, [ folder ]) ->
          let* () = allowed [ Out ] in
          Ok (App (Pack { folder; out = value Out }))
      | `Said (Keygen, []) ->
          let* () = allowed [ Key ] in
          Ok (App (Keygen { key = value Key }))
      | `Said (Sign, [ package ]) ->
          let* () = allowed [ Key ] in
          Ok (App (Sign { package; key = value Key }))
      | `Said (Install, [ target ]) ->
          let* () = allowed [ Yes ] in
          Ok (App (Install { target; consent }))
      | `Said (Update, ([] | [ _ ])) ->
          let* () = allowed [ Yes ] in
          Ok (App (Update { name = List.nth_opt positional 1; consent }))
      | `Said (Remove, [ name ]) -> (
          let* () = allowed [ Keep_data; Delete_data ] in
          match (Apps.App.Name.of_string name, List.mem Flag.Keep_data on, List.mem Flag.Delete_data on) with
          | None, _, _ -> fail (Bad_value { flag = flagged Name; value = name; expected = "an installed app's name, such as snake" })
          | Some _, true, true -> fail (Bad_value { flag = flagged Keep_data; value = "--" ^ flagged Delete_data; expected = "one of --keep-data and --delete-data" })
          | Some name, true, false -> Ok (App (Remove { name; data = Keep_data }))
          | Some name, false, true -> Ok (App (Remove { name; data = Delete_data }))
          | Some name, false, false -> Ok (App (Remove { name; data = Ask_about_data })))
      | `Said (Publish, [ package ]) ->
          let* () = allowed [ Store; Title; Key ] in
          Option.fold ~none:(fail (Missing_value (flagged Store)))
            ~some:(fun store -> Ok (App (Publish { package; store; title = value Title; key = value Key })))
            (value Store)
      | `Said (List, []) ->
          let* () = allowed [] in
          Ok (App Listed)
      | `Nothing -> fail (Missing_argument { verb = said verb; argument = "pack, keygen, sign, install, update, remove, publish or list" })
      | _ ->
          fail
            (Bad_value
               {
                 flag = said verb;
                 value = String.concat " " positional;
                 expected = "pack FOLDER, keygen, sign FILE, install TARGET, update [NAME], remove NAME, publish FILE or list";
               }))
  | Cloud -> (
      let named flag given =
        Option.fold
          ~none:(fail (Bad_value { flag = flagged flag; value = given; expected = "a name of 1 to 64 bytes, no control characters" }))
          ~some:(fun name -> Ok name) (Cloud_wire.Name.of_string given)
      in
      match sub Cloud_verb.of_json with
      | `Said (Login, []) -> (
          let* () = allowed [ Name; With; Email; Server; Device ] in
          match ((value Name, value With, value Email), value Server) with
          | (None, None, None), _ -> fail (Missing_value (flagged With))
          | _, None -> fail (Missing_value (flagged Server))
          | (Some _, Some _, _ | Some _, _, Some _ | _, Some _, Some _), _ -> fail (Bad_value { flag = flagged With; value = "several"; expected = "one of --with, --email or --name" })
          | given, Some server ->
              let* login =
                match given with
                | Some name, _, _ -> Result.map (fun name -> By_name name) (named Name name)
                | _, Some word, _ ->
                    Option.fold
                      ~none:(fail (Bad_value { flag = flagged With; value = word; expected = "github, google, microsoft or apple" }))
                      ~some:(fun provider -> Ok (In_browser (With provider)))
                      (Cloud_wire.Provider.of_string word)
                | _, _, Some text ->
                    Option.fold
                      ~none:(fail (Bad_value { flag = flagged Email; value = text; expected = "a work email address" }))
                      ~some:(fun email -> Ok (In_browser (At_work email)))
                      (Cloud_wire.Email.of_string text)
                | None, None, None -> fail (Missing_value (flagged With))
              in
              let* server =
                Option.fold
                  ~none:(fail (Bad_value { flag = flagged Server; value = server; expected = "an origin such as http://127.0.0.1:8790" }))
                  ~some:(fun server -> Ok server) (Cloud_wire.Origin.of_string server)
              in
              let* device = Option.fold ~none:(Ok None) ~some:(fun given -> Result.map Option.some (named Device given)) (value Device) in
              Ok (Cloud (Login { login; server; device })))
      | `Said (Devices, []) ->
          let* () = allowed [ Json ] in
          Ok (Cloud (Devices output))
      | `Said (Revoke, [ device ]) ->
          let* () = allowed [] in
          let* device = named Device device in
          Ok (Cloud (Revoke { device }))
      | `Said (Connect, [ device ]) ->
          let* () = allowed [ Relay ] in
          let* device = named Device device in
          Ok (Cloud (Connect { device; route = (match List.mem Flag.Relay on with true -> Relay_only | false -> Direct_first) }))
      | `Nothing -> fail (Missing_argument { verb = said verb; argument = "login, devices, revoke or connect" })
      | _ -> fail (Bad_value { flag = said verb; value = String.concat " " positional; expected = "login, devices, revoke DEVICE or connect DEVICE" }))

let arguments t =
  let said = Derived.Word.said Verb.to_json in
  let flag name = "--" ^ Derived.Word.said Flag.to_json name in
  let given name = Option.fold ~none:[] ~some:(fun value -> [ flag name; value ]) in
  let json = function Json -> [ flag Json ] | Text -> [] in
  let scope { host; project } = given Host host @ given Project project in
  let item = function Goal id | Agent id -> id in
  let line verb flags positional =
    (said verb :: flags) @ if List.exists (fun word -> String.starts_with ~prefix:"-" word) positional then "--" :: positional else positional
  in
  let daemon verb flags = said Daemon :: Derived.Word.said Daemon_verb.to_json verb :: flags in
  let app verb flags positional = line App flags (Derived.Word.said App_verb.to_json verb :: positional) in
  let cloud verb flags positional = line Cloud flags (Derived.Word.said Cloud_verb.to_json verb :: positional) in
  match t with
  | Help -> [ said Help ]
  | Core { project; shell; packs; mode; page } ->
      line Core
        (given Shell shell @ given Packs packs
        @ (match mode with Protocol.Safe_stack -> [ flag Safe ] | Full_stack -> [])
        @ match page with In_window -> [ flag Window ] | Printed -> [])
        (Option.to_list project)
  | Daemon Start -> daemon Start []
  | Daemon (Stop End_cores) -> daemon Stop []
  | Daemon (Stop Keep_cores) -> daemon Stop [ flag Keep_cores ]
  | Daemon Status -> daemon Status []
  | Daemon Run -> daemon Run []
  | Daemon Attach -> daemon Attach []
  | Open { folder; host; output } -> line Open (given Host host @ json output) (Option.to_list folder)
  | Close { project; host } -> line Close (given Host host) [ project ]
  | Ls { scope = where; output } -> line Ls (scope where @ json output) []
  | Run { goal; scope = where; timeout; person; output } ->
      line Run
        (scope where
        @ given Timeout (Option.map string_of_int timeout)
        @ (match person with Keep_waiting -> [ flag Wait_person ] | Give_up -> [])
        @ json output)
        [ goal ]
  | Attach { item = which; scope = where; output } -> line Attach (scope where @ json output) [ item which ]
  | Logs { item = which; scope = where; output } -> line Logs (scope where @ json output) [ item which ]
  | Send { recipient; text; scope = where } -> line Send (scope where) [ (match recipient with To_question id | To_agent id | To_goal id -> id); text ]
  | Wait { goal; scope = where; timeout; output } -> line Wait (scope where @ given Timeout (Option.map string_of_int timeout) @ json output) [ goal ]
  | Stop { item = which; scope = where } -> line Stop (scope where) [ item which ]
  | Permit { consent; grant; scope = where } -> line Permit (scope where) [ consent; fst (List.find (fun (_, known) -> known = grant) grants) ]
  | Threads { worktree; branch; scope = where; output } -> line Threads (given Worktree worktree @ given Branch branch @ scope where @ json output) []
  | Thread { thread; scope = where; output } -> line Thread (scope where @ json output) [ thread ]
  | Usage { scope = where; output } -> line Usage (scope where @ json output) []
  | Sessions { query; scope = where; output } -> line Sessions (given Query query @ scope where @ json output) []
  | Rewind { goal; scope = where } -> line Rewind (scope where) [ goal ]
  | Remote { remote; output } ->
      line Remote
        (given Ssh_config remote.config
        @ given Remote_home (Option.map Remote_home.to_string remote.home)
        @ (match remote.trust with Accept_new -> [ flag Accept_new ] | Known_hosts -> [])
        @ List.concat_map (fun hop -> [ flag Jump; Target.to_string hop ]) remote.jump
        @ List.concat_map (fun variable -> [ flag Env; Remote_variable.name variable ^ "=" ^ Remote_variable.value variable ]) remote.env
        @ json output)
        [ Target.to_string remote.target ]
  | Hosts output -> said Hosts :: json output
  | Disconnect { host } -> line Disconnect [] [ host ]
  | Version output -> said Version :: json output
  | Bundle { out } -> line Bundle [] [ out ]
  | Mcp { core; token; transport } ->
      line Mcp
        ((match core with Of_project project -> given Project project | At url -> [ flag Url; url ])
        @ given Token token
        @ match transport with Http -> [ flag Http ] | Stdio -> [])
        []
  | Bring { link; project; name; email } -> line Bring (given Project project @ given Name name @ given Email email) [ link ]
  | Evidence_export { project; period; filters; format; out } ->
      line Evidence
        ([ flag Project; project; flag From; Evidence.Day.to_string period.from; flag To; Evidence.Day.to_string period.until ]
        @ (match filters.standing with Merged_only -> [ flag Merged ] | Any_standing -> [])
        @ (match filters.authors with Agents_only -> [ flag Agents ] | Any_author -> [])
        @ [ flag Format; Derived.Word.said Evidence.Export.format_to_json format; flag Out; out ])
        [ Derived.Word.said Evidence_verb.to_json Export ]
  | Evidence_verify { pack; project } -> line Evidence (given Project project) [ Derived.Word.said Evidence_verb.to_json Verify; pack ]
  | New_app { name; starter; within } ->
      line New ([ flag Kind; Apps.Starter.to_string starter ] @ given In within) [ Derived.Word.said Made.to_json App; Apps.App.Name.to_string name ]
  | App verb -> (
      let yes = function Assume_yes -> [ flag Yes ] | Ask_person -> [] in
      match verb with
      | Pack { folder; out } -> app Pack (given Out out) [ folder ]
      | Keygen { key } -> app Keygen (given Key key) []
      | Sign { package; key } -> app Sign (given Key key) [ package ]
      | Install { target; consent } -> app Install (yes consent) [ target ]
      | Update { name; consent } -> app Update (yes consent) (Option.to_list name)
      | Remove { name; data } ->
          app Remove (match data with Keep_data -> [ flag Keep_data ] | Delete_data -> [ flag Delete_data ] | Ask_about_data -> []) [ Apps.App.Name.to_string name ]
      | Publish { package; store; title; key } -> app Publish ([ flag Store; store ] @ given Title title @ given Key key) [ package ]
      | Listed -> app List [] [])
  | Cloud verb -> (
      match verb with
      | Login { login; server; device } ->
          cloud Login
            ((match login with
             | By_name name -> [ flag Name; Cloud_wire.Name.to_string name ]
             | In_browser (With provider) -> [ flag With; Cloud_wire.Provider.to_string provider ]
             | In_browser (At_work email) -> [ flag Email; Cloud_wire.Email.to_string email ])
            @ [ flag Server; Cloud_wire.Origin.to_string server ]
            @ given Device (Option.map Cloud_wire.Name.to_string device))
            []
      | Devices output -> cloud Devices (json output) []
      | Revoke { device } -> cloud Revoke [] [ Cloud_wire.Name.to_string device ]
      | Connect { device; route } -> cloud Connect (match route with Relay_only -> [ flag Relay ] | Direct_first -> []) [ Cloud_wire.Name.to_string device ])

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
