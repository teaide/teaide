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

type error = Refused of string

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

(** How [teaide permit] says a grant. *)
module Grant_word = struct
  type t = Once [@name "once"] | Always [@name "always"] | Deny [@name "deny"] | Revoke [@name "revoke"]
  [@@deriving json, enumerate] [@@compact_variants]

  let grant = function Once -> Protocol.Once | Always -> Always | Deny -> Deny | Revoke -> Grant_revoked
  let of_grant : Protocol.grant -> t = function Once -> Once | Always -> Always | Deny -> Deny | Grant_revoked -> Revoke
end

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
  let open Cmdliner in
  let said = Derived.Word.said Verb.to_json in
  let spelled name = Derived.Word.said Flag.to_json name in
  let parsed_as docv expected parse print =
    Arg.Conv.make ~docv
      ~parser:(fun given -> Option.to_result ~none:(Printf.sprintf "%S is not %s" given expected) (parse given))
      ~pp:(fun formatter value -> Format.pp_print_string formatter (print value))
      ()
  in
  let checked docv parse print =
    Arg.Conv.make ~docv ~parser:parse ~pp:(fun formatter value -> Format.pp_print_string formatter (print value)) ()
  in
  let words print all = Arg.enum (List.map (fun value -> (print value, value)) all) in
  let text name = Arg.(value & opt (some string) None & info [ spelled name ]) in
  let needed name docv given = Arg.(required & opt (some given) None & info [ spelled name ] ~docv) in
  let switch name off on = Arg.(value & vflag off [ (on, info [ spelled name ]) ]) in
  let at place docv given = Arg.(required & pos place (some given) None & info [] ~docv) in
  let maybe docv = Arg.(value & pos 0 (some string) None & info [] ~docv) in
  let output = switch Json Text Json in
  let scope = Term.(const (fun host project -> { host; project }) $ text Host $ text Project) in
  let digits given = String.for_all (function '0' .. '9' -> true | _ -> false) given in
  let id docv expected prefixes print =
    parsed_as docv expected
      (fun given ->
        Option.map
          (fun (_, make) -> make given)
          (List.find_opt (fun (prefix, _) -> String.length given > 1 && given.[0] = prefix && digits (String.sub given 1 (String.length given - 1))) prefixes))
      print
  in
  let item = id "ID" "a goal (g3) or an agent (a7)" [ ('g', fun given -> Goal given); ('a', fun given -> Agent given) ] (function Goal id | Agent id -> id) in
  let goal = id "GOAL" "a goal (g3)" [ ('g', Fun.id) ] Fun.id in
  let timeout =
    Arg.(
      value
      & opt
          (some
             (parsed_as "S" "a whole number of seconds above 0"
                (fun given -> match int_of_string_opt given with Some number when number > 0 && digits given -> Some number | Some _ | None -> None)
                string_of_int))
          None
      & info [ spelled Timeout ])
  in
  let target = checked "DESTINATION" (fun given -> Result.map_error (fun (`Target error) -> Yojson.Safe.to_string (Target.json_of_error error)) (Target.parse given)) Target.to_string in
  let cloud_name = parsed_as "NAME" "a name of 1 to 64 bytes, no control characters" Cloud_wire.Name.of_string Cloud_wire.Name.to_string in
  let consent = switch Yes Ask_person Assume_yes in
  let command verb term = Cmd.v (Cmd.info (said verb)) term in
  let sub to_json verb term = Cmd.v (Cmd.info (Derived.Word.said to_json verb)) term in
  let group verb commands = Cmd.group (Cmd.info (said verb)) commands in
  let core =
    Term.(
      const (fun project shell packs mode page -> Core { project; shell; packs; mode; page })
      $ maybe "FOLDER" $ text Shell $ text Packs
      $ switch Safe Protocol.Full_stack Protocol.Safe_stack
      $ switch Window Printed In_window)
  in
  let daemon =
    group Daemon
      [
        sub Daemon_verb.to_json Daemon_verb.Start (Term.const (Daemon Start));
        sub Daemon_verb.to_json Daemon_verb.Stop Term.(const (fun cores -> Daemon (Stop cores)) $ switch Keep_cores End_cores Keep_cores);
        sub Daemon_verb.to_json Daemon_verb.Status (Term.const (Daemon Status));
        sub Daemon_verb.to_json Daemon_verb.Run (Term.const (Daemon Run));
        sub Daemon_verb.to_json Daemon_verb.Attach (Term.const (Daemon Attach));
      ]
  in
  let remote =
    Term.(
      const (fun target config home trust jump env output -> Remote { remote = { target; config; home; trust; jump; env }; output })
      $ at 0 "DESTINATION" target $ text Ssh_config
      $ Arg.(
          value
          & opt
              (some
                 (checked "DIR"
                    (fun given -> Result.map_error (fun (`Remote_home (Remote_home.Unsafe _)) -> "a folder of letters, digits, . _ / and -") (Remote_home.parse given))
                    Remote_home.to_string))
              None
          & info [ spelled Remote_home ])
      $ switch Accept_new Known_hosts Accept_new
      $ Arg.(value & opt_all target [] & info [ spelled Jump ])
      $ Arg.(
          value
          & opt_all
              (checked "NAME=VALUE"
                 (fun given ->
                   Result.map_error
                     (fun (`Remote_variable (Remote_variable.Unsafe _)) -> "NAME=VALUE, the value of letters, digits and . _ / : @ % + = , -")
                     (Remote_variable.of_assignment given))
                 (fun variable -> Remote_variable.name variable ^ "=" ^ Remote_variable.value variable))
              []
          & info [ spelled Env ])
      $ output)
  in
  let mcp =
    Term.(
      term_result'
        (const (fun project url token transport ->
             match (project, url) with
             | Some _, Some _ -> Error "either --project or --url, not both"
             | None, Some url -> Ok (Mcp { core = At url; token; transport })
             | project, None -> Ok (Mcp { core = Of_project project; token; transport }))
        $ text Project $ text Url $ text Token $ switch Http Stdio Http))
  in
  let made =
    group New
      [
        sub Made.to_json App
          Term.(
            const (fun name starter within -> New_app { name; starter; within })
            $ at 0 "NAME" (parsed_as "NAME" "lowercase words joined by hyphens, such as star-field" Apps.App.Name.of_string Apps.App.Name.to_string)
            $ Arg.(value & opt (words Apps.Starter.to_string Apps.Starter.all) Apps.Starter.View & info [ spelled Kind ])
            $ text In);
      ]
  in
  let evidence =
    let day = parsed_as "YYYY-MM-DD" "a day written YYYY-MM-DD" Evidence.Day.of_string Evidence.Day.to_string in
    group Evidence
      [
        sub Evidence_verb.to_json Export
          Term.(
            term_result'
              (const (fun project from until format out standing authors ->
                   Result.map
                     (fun period ->
                       Evidence_export
                         {
                           project;
                           period;
                           filters = { authors; standing };
                           format =
                             Option.value format
                               ~default:
                                 (Option.fold ~none:Evidence.Export.Json
                                    ~some:(fun (Html_extension.Html | Htm) -> Evidence.Export.Html)
                                    (Derived.Word.read Html_extension.of_json (Filename.extension out)));
                           out;
                         })
                     (Result.map_error (fun (`Period error) -> Evidence.Period.explained error) (Evidence.Period.make ~from ~until)))
              $ needed Project "P" Arg.string $ needed From "YYYY-MM-DD" day $ needed To "YYYY-MM-DD" day
              $ Arg.(
                  value
                  & opt (some (words (Derived.Word.said Evidence.Export.format_to_json) Evidence.Export.all_of_format)) None
                  & info [ spelled Format ])
              $ needed Out "FILE" Arg.string
              $ switch Merged Evidence.Pack.Any_standing Evidence.Pack.Merged_only
              $ switch Agents Evidence.Pack.Any_author Evidence.Pack.Agents_only));
        sub Evidence_verb.to_json Verify Term.(const (fun pack project -> Evidence_verify { pack; project }) $ at 0 "FILE" Arg.string $ text Project);
      ]
  in
  let app =
    let named = parsed_as "NAME" "an installed app's name, such as snake" Apps.App.Name.of_string Apps.App.Name.to_string in
    group App
      [
        sub App_verb.to_json Pack Term.(const (fun folder out -> App (Pack { folder; out })) $ at 0 "FOLDER" Arg.string $ text Out);
        sub App_verb.to_json Keygen Term.(const (fun key -> App (Keygen { key })) $ text Key);
        sub App_verb.to_json Sign Term.(const (fun package key -> App (Sign { package; key })) $ at 0 "FILE" Arg.string $ text Key);
        sub App_verb.to_json Install Term.(const (fun target consent -> App (Install { target; consent })) $ at 0 "TARGET" Arg.string $ consent);
        sub App_verb.to_json Update Term.(const (fun name consent -> App (Update { name; consent })) $ maybe "NAME" $ consent);
        sub App_verb.to_json Remove
          Term.(
            const (fun name data -> App (Remove { name; data }))
            $ at 0 "NAME" named
            $ Arg.(value & vflag Ask_about_data [ (Keep_data, info [ spelled Keep_data ]); (Delete_data, info [ spelled Delete_data ]) ]));
        sub App_verb.to_json Publish
          Term.(
            const (fun package store title key -> App (Publish { package; store; title; key }))
            $ at 0 "FILE" Arg.string $ needed Store "DIR" Arg.string $ text Title $ text Key);
        sub App_verb.to_json List (Term.const (App Listed));
      ]
  in
  let cloud =
    group Cloud
      [
        sub Cloud_verb.to_json Login
          Term.(
            term_result'
              (const (fun name provider email server device ->
                   match (name, provider, email) with
                   | Some name, None, None -> Ok (Cloud (Login { login = By_name name; server; device }))
                   | None, Some provider, None -> Ok (Cloud (Login { login = In_browser (With provider); server; device }))
                   | None, None, Some email -> Ok (Cloud (Login { login = In_browser (At_work email); server; device }))
                   | None, None, None | Some _, Some _, _ | Some _, _, Some _ | _, Some _, Some _ -> Error "one of --with, --email or --name")
              $ Arg.(value & opt (some cloud_name) None & info [ spelled Name ])
              $ Arg.(value & opt (some (words Cloud_wire.Provider.to_string Cloud_wire.Provider.all)) None & info [ spelled With ])
              $ Arg.(value & opt (some (parsed_as "WORK_EMAIL" "a work email address" Cloud_wire.Email.of_string Cloud_wire.Email.to_string)) None & info [ spelled Email ])
              $ needed Server "URL" (parsed_as "URL" "an origin such as http://127.0.0.1:8790" Cloud_wire.Origin.of_string Cloud_wire.Origin.to_string)
              $ Arg.(value & opt (some cloud_name) None & info [ spelled Device ])));
        sub Cloud_verb.to_json Devices Term.(const (fun output -> Cloud (Devices output)) $ output);
        sub Cloud_verb.to_json Revoke Term.(const (fun device -> Cloud (Revoke { device })) $ at 0 "DEVICE" cloud_name);
        sub Cloud_verb.to_json Connect Term.(const (fun device route -> Cloud (Connect { device; route })) $ at 0 "DEVICE" cloud_name $ switch Relay Direct_first Relay_only);
      ]
  in
  let teaide =
    Cmd.group (Cmd.info "teaide")
      [
        command Core core;
        daemon;
        command Open Term.(const (fun folder host output -> Open { folder; host; output }) $ maybe "FOLDER" $ text Host $ output);
        command Close Term.(const (fun project host -> Close { project; host }) $ at 0 "PROJECT" Arg.string $ text Host);
        command Ls Term.(const (fun scope output -> Ls { scope; output }) $ scope $ output);
        command Run
          Term.(
            const (fun goal scope timeout person output -> Run { goal; scope; timeout; person; output })
            $ at 0 "GOAL" Arg.string $ scope $ timeout $ switch Wait_person Give_up Keep_waiting $ output);
        command Attach Term.(const (fun item scope output -> Attach { item; scope; output }) $ at 0 "ID" item $ scope $ output);
        command Logs Term.(const (fun item scope output -> Logs { item; scope; output }) $ at 0 "ID" item $ scope $ output);
        command Send
          Term.(
            const (fun recipient text scope -> Send { recipient; text; scope })
            $ at 0 "ID"
                (id "ID" "a question (q12), an agent (a7) or a goal (g3)"
                   [ ('q', fun given -> To_question given); ('a', fun given -> To_agent given); ('g', fun given -> To_goal given) ]
                   (function To_question id | To_agent id | To_goal id -> id))
            $ at 1 "TEXT" Arg.string $ scope);
        command Wait Term.(const (fun goal scope timeout output -> Wait { goal; scope; timeout; output }) $ at 0 "GOAL" goal $ scope $ timeout $ output);
        command Stop Term.(const (fun item scope -> Stop { item; scope }) $ at 0 "ID" item $ scope);
        command Permit
          Term.(
            const (fun consent grant scope -> Permit { consent; grant = Grant_word.grant grant; scope })
            $ at 0 "CONSENT" (id "CONSENT" "a consent (c42)" [ ('c', Fun.id) ] Fun.id)
            $ at 1 "GRANT" (words (Derived.Word.said Grant_word.to_json) Grant_word.all)
            $ scope);
        command Threads
          Term.(const (fun worktree branch scope output -> Threads { worktree; branch; scope; output }) $ text Worktree $ text Branch $ scope $ output);
        command Thread Term.(const (fun thread scope output -> Thread { thread; scope; output }) $ at 0 "ID" Arg.string $ scope $ output);
        command Usage Term.(const (fun scope output -> Usage { scope; output }) $ scope $ output);
        command Sessions Term.(const (fun query scope output -> Sessions { query; scope; output }) $ text Query $ scope $ output);
        command Rewind Term.(const (fun goal scope -> Rewind { goal; scope }) $ at 0 "GOAL" goal $ scope);
        command Remote remote;
        command Hosts Term.(const (fun output -> Hosts output) $ output);
        command Disconnect Term.(const (fun host -> Disconnect { host }) $ at 0 "HOST" Arg.string);
        command Version Term.(const (fun output -> Version output) $ output);
        command Bundle Term.(const (fun out -> Bundle { out }) $ at 0 "FILE" Arg.string);
        command Mcp mcp;
        command Bring
          Term.(
            const (fun link project name email -> Bring { link; project; name; email }) $ at 0 "LINK" Arg.string $ text Project $ text Name $ text Email);
        made;
        evidence;
        app;
        cloud;
        command Help (Term.const Help);
      ]
  in
  let refused = Buffer.create 256 in
  let err = Format.formatter_of_buffer refused in
  let read given =
    match Cmd.eval_value ~help:(Format.make_formatter (fun _ _ _ -> ()) ignore) ~err ~catch:false ~env:(fun _ -> None) ~argv:(Array.of_list ("teaide" :: given)) teaide with
    | Ok (`Ok t) -> Ok t
    | Ok (`Help | `Version) -> Ok Help
    | Error (`Parse | `Term | `Exn) ->
        Format.pp_print_flush err ();
        let plain = Buffer.create 256 in
        let rec walk at =
          match (at < Buffer.length refused, at < Buffer.length refused && Buffer.nth refused at = '\027') with
          | false, _ -> ()
          | true, true -> walk (Option.fold ~none:(Buffer.length refused) ~some:(fun ending -> ending + 1) (String.index_from_opt (Buffer.contents refused) at 'm'))
          | true, false ->
              Buffer.add_char plain (Buffer.nth refused at);
              walk (at + 1)
        in
        walk 0;
        Error (`Cli (Refused (String.trim (Buffer.contents plain))))
  in
  match arguments with
  | [] -> Ok (Core { project = None; shell = None; packs = None; mode = Full_stack; page = In_window })
  | ("-h" | "--help") :: _ -> Ok Help
  | first :: _ -> read (Option.fold ~none:(said Core :: arguments) ~some:(fun _ -> arguments) (Derived.Word.read Verb.of_json first))

let arguments t =
  let said = Derived.Word.said Verb.to_json in
  let flag name = "--" ^ Derived.Word.said Flag.to_json name in
  let given name = Option.fold ~none:[] ~some:(fun value -> [ flag name; value ]) in
  let json = function Json -> [ flag Json ] | Text -> [] in
  let scope { host; project } = given Host host @ given Project project in
  let item = function Goal id | Agent id -> id in
  let path words flags positional =
    words @ flags @ if List.exists (fun word -> String.starts_with ~prefix:"-" word) positional then "--" :: positional else positional
  in
  let line verb flags positional = path [ said verb ] flags positional in
  let daemon verb flags = said Daemon :: Derived.Word.said Daemon_verb.to_json verb :: flags in
  let app verb flags positional = path [ said App; Derived.Word.said App_verb.to_json verb ] flags positional in
  let cloud verb flags positional = path [ said Cloud; Derived.Word.said Cloud_verb.to_json verb ] flags positional in
  let evidence verb flags positional = path [ said Evidence; Derived.Word.said Evidence_verb.to_json verb ] flags positional in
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
  | Permit { consent; grant; scope = where } -> line Permit (scope where) [ consent; Derived.Word.said Grant_word.to_json (Grant_word.of_grant grant) ]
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
      evidence Export
        ([ flag Project; project; flag From; Evidence.Day.to_string period.from; flag To; Evidence.Day.to_string period.until ]
        @ (match filters.standing with Merged_only -> [ flag Merged ] | Any_standing -> [])
        @ (match filters.authors with Agents_only -> [ flag Agents ] | Any_author -> [])
        @ [ flag Format; Derived.Word.said Evidence.Export.format_to_json format; flag Out; out ])
        []
  | Evidence_verify { pack; project } -> evidence Verify (given Project project) [ pack ]
  | New_app { name; starter; within } ->
      path [ said New; Derived.Word.said Made.to_json App ] ([ flag Kind; Apps.Starter.to_string starter ] @ given In within) [ Apps.App.Name.to_string name ]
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

let json_of_error (Refused text) = Fault.json { (Fault.coded Bad_request) with text = Some text }
