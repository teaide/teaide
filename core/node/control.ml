type request =
  | Status
  | Projects
  | Open of { folder : string }
  | Close of { project : string }
  | Call of { project : string; integration : string; tool : string; arguments : Yojson.Safe.t }
  | Command of { project : string; command : Yojson.Safe.t }
  | Hosts
  | Connect of Cli.remote
  | Disconnect of { host : string }
  | Stop of Cli.cores
  | Files of { folder : string; asked : Scheme.request }

type envelope = { id : string; host : string option; request : request }
type answer = { answered : string; outcome : (Yojson.Safe.t, Yojson.Safe.t) result }
type error = Malformed of string

let version = 3
let failure code fields = `Assoc (("code", `String code) :: fields)
let code json = match json with `Assoc fields -> ( match List.assoc_opt "code" fields with Some (`String code) -> code | _ -> "failed") | _ -> "failed"
let optional = Option.fold ~none:`Null ~some:(fun text -> `String text)

let envelope_to_json { id; host; request } =
  let op name fields = `Assoc ([ ("id", `String id); ("host", optional host); ("op", `String name) ] @ fields) in
  match request with
  | Status -> op "status" []
  | Projects -> op "projects" []
  | Open { folder } -> op "open" [ ("folder", `String folder) ]
  | Close { project } -> op "close" [ ("project", `String project) ]
  | Call { project; integration; tool; arguments } ->
      op "call" [ ("project", `String project); ("integration", `String integration); ("tool", `String tool); ("arguments", arguments) ]
  | Command { project; command } -> op "command" [ ("project", `String project); ("command", command) ]
  | Hosts -> op "hosts" []
  | Connect remote ->
      op "connect"
        [
          ("target", `String (Target.to_string remote.target));
          ("config", optional remote.config);
          ("home", optional (Option.map Remote_home.to_string remote.home));
          ("trust", `String (match remote.trust with Known_hosts -> "known_hosts" | Accept_new -> "accept_new"));
          ("jump", `List (List.map (fun hop -> `String (Target.to_string hop)) remote.jump));
          ("env", `Assoc (List.map (fun variable -> (Remote_variable.name variable, `String (Remote_variable.value variable))) remote.env));
        ]
  | Disconnect { host = which } -> op "disconnect" [ ("which", `String which) ]
  | Stop cores -> op "stop" [ ("cores", `String (match cores with End_cores -> "end" | Keep_cores -> "keep")) ]
  | Files { folder; asked } -> op "files" [ ("folder", `String folder); ("asked", Files.request_to_json asked) ]

let envelope_of_json json =
  let open Yojson.Safe.Util in
  let text key = to_string (member key json) in
  let target given = match Target.parse given with Ok target -> target | Error (`Target _) -> raise (Type_error ("bad target " ^ given, `Null)) in
  match
    let request =
      match text "op" with
      | "status" -> Status
      | "projects" -> Projects
      | "open" -> Open { folder = text "folder" }
      | "close" -> Close { project = text "project" }
      | "call" -> Call { project = text "project"; integration = text "integration"; tool = text "tool"; arguments = member "arguments" json }
      | "command" -> Command { project = text "project"; command = member "command" json }
      | "hosts" -> Hosts
      | "connect" ->
          Connect
            {
              target = target (text "target");
              config = to_string_option (member "config" json);
              home =
                Option.map
                  (fun given -> Result.fold ~ok:Fun.id ~error:(fun (`Remote_home (Remote_home.Unsafe found)) -> raise (Type_error ("an unsafe remote home " ^ found, `Null))) (Remote_home.parse given))
                  (to_string_option (member "home" json));
              trust = (match text "trust" with "accept_new" -> Accept_new | _ -> Known_hosts);
              jump = List.map (fun hop -> target (to_string hop)) (to_list (member "jump" json));
              env =
                List.map
                  (fun (name, value) ->
                    Result.fold ~ok:Fun.id
                      ~error:(fun (`Remote_variable (Remote_variable.Unsafe found)) -> raise (Type_error ("an unsafe remote variable " ^ found, `Null)))
                      (Remote_variable.parse ~name ~value:(to_string value)))
                  (to_assoc (member "env" json));
            }
      | "disconnect" -> Disconnect { host = text "which" }
      | "stop" -> Stop (match text "cores" with "keep" -> Keep_cores | _ -> End_cores)
      | "files" ->
          Files
            {
              folder = text "folder";
              asked = Result.fold ~ok:Fun.id ~error:(fun (`Derived (Derived.Misshapen | Unknown_case)) -> raise (Type_error ("a file request this version does not know", `Null))) (Files.request_of_json (member "asked" json));
            }
      | other -> raise (Type_error ("unknown op " ^ other, `Null))
    in
    { id = text "id"; host = to_string_option (member "host" json); request }
  with
  | envelope -> Ok envelope
  | exception Type_error (report, _) -> Error (`Control (Malformed report))

let answer_to_json { answered; outcome } =
  `Assoc
    (("id", `String answered)
    :: (match outcome with Ok result -> [ ("ok", result) ] | Error error -> [ ("error", error) ]))

let answer_of_json json =
  let open Yojson.Safe.Util in
  match (member "id" json, member "ok" json, member "error" json) with
  | `String answered, `Null, `Null -> Ok { answered; outcome = Ok `Null }
  | `String answered, `Null, error -> Ok { answered; outcome = Error error }
  | `String answered, result, _ -> Ok { answered; outcome = Ok result }
  | _ -> Error (`Control (Malformed (Yojson.Safe.to_string json)))
  | exception Type_error (report, _) -> Error (`Control (Malformed report))
