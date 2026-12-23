open Jsonkit.Primitives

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
  | Surroundings of { under : string }

type envelope = { id : string; host : string option; request : request }
type answer = { answered : string; outcome : (Yojson.Safe.t, Yojson.Safe.t) result }
type error = Malformed of string

(** A request as one line carries it: its op, and the fields of that op. *)
module Line = struct
  type op =
    | Status [@name "status"]
    | Projects [@name "projects"]
    | Open [@name "open"]
    | Close [@name "close"]
    | Call [@name "call"]
    | Command [@name "command"]
    | Hosts [@name "hosts"]
    | Connect [@name "connect"]
    | Disconnect [@name "disconnect"]
    | Stop [@name "stop"]
    | Files [@name "files"]
    | Surroundings [@name "surroundings"]
  [@@deriving json] [@@compact_variants]

  type t = {
    id : string;
    host : string option; [@option]
    op : op;
    folder : string option; [@option] [@drop_default]
    project : string option; [@option] [@drop_default]
    integration : string option; [@option] [@drop_default]
    tool : string option; [@option] [@drop_default]
    arguments : Derived.Foreign.t option; [@option] [@drop_default]
    command : Derived.Foreign.t option; [@option] [@drop_default]
    target : string option; [@option] [@drop_default]
    config : string option option; [@option] [@drop_default]  (** Null where there is none. *)
    home : string option option; [@option] [@drop_default]
    trust : string option; [@option] [@drop_default]
    jump : string list option; [@option] [@drop_default]
    env : string Derived.Keyed.t option; [@option] [@drop_default]
    which : string option; [@option] [@drop_default]
    cores : string option; [@option] [@drop_default]
    asked : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving json]
end

(** An answer as one line carries it. *)
type said = { id : string; ok : Derived.Foreign.t option; [@option] [@drop_default] error : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving json]

let version = 3

let envelope_to_json { id; host; request } =
  let line op =
    {
      Line.id;
      host;
      op;
      folder = None;
      project = None;
      integration = None;
      tool = None;
      arguments = None;
      command = None;
      target = None;
      config = None;
      home = None;
      trust = None;
      jump = None;
      env = None;
      which = None;
      cores = None;
      asked = None;
    }
  in
  let foreign json = Some (Derived.Foreign.taken json) in
  (Line.to_json
     (match request with
     | Status -> line Status
     | Projects -> line Projects
     | Open { folder } -> { (line Open) with folder = Some folder }
     | Close { project } -> { (line Close) with project = Some project }
     | Call { project; integration; tool; arguments } ->
         { (line Call) with project = Some project; integration = Some integration; tool = Some tool; arguments = foreign arguments }
     | Command { project; command } -> { (line Command) with project = Some project; command = foreign command }
     | Hosts -> line Hosts
     | Connect remote ->
         {
           (line Connect) with
           target = Some (Target.to_string remote.target);
           config = Some remote.config;
           home = Some (Option.map Remote_home.to_string remote.home);
           trust = Some (match remote.trust with Known_hosts -> "known_hosts" | Accept_new -> "accept_new");
           jump = Some (List.map Target.to_string remote.jump);
           env = Some (Keyed (List.map (fun variable -> (Remote_variable.name variable, Remote_variable.value variable)) remote.env));
         }
     | Disconnect { host = which } -> { (line Disconnect) with which = Some which }
     | Stop cores -> { (line Stop) with cores = Some (match cores with End_cores -> "end" | Keep_cores -> "keep") }
     | Files { folder; asked } -> { (line Files) with folder = Some folder; asked = foreign (Files.request_to_json asked) }
     | Surroundings { under } -> { (line Surroundings) with folder = Some under })
    :> Yojson.Safe.t)

let envelope_of_json json =
  let open Result.Syntax in
  let malformed report = `Control (Malformed report) in
  let* (line : Line.t) = Result.map_error (fun (`Derived _) -> malformed "not a request of this version") (Derived.read Line.of_json json) in
  let needs name = Option.to_result ~none:(malformed ("no " ^ name)) in
  let targeted given = Result.map_error (fun (`Target _) -> malformed ("bad target " ^ given)) (Target.parse given) in
  let each read given = List.fold_right (fun item read_ -> Result.bind read_ (fun rest -> Result.map (fun item -> item :: rest) (read item))) given (Ok []) in
  let given = Option.fold ~none:`Null ~some:Derived.Foreign.given in
  let* request =
    match line.op with
    | Status -> Ok Status
    | Projects -> Ok Projects
    | Open -> Result.map (fun folder -> Open { folder }) (needs "folder" line.folder)
    | Close -> Result.map (fun project -> Close { project }) (needs "project" line.project)
    | Call ->
        let* project = needs "project" line.project in
        let* integration = needs "integration" line.integration in
        let* tool = needs "tool" line.tool in
        Ok (Call { project; integration; tool; arguments = given line.arguments })
    | Command -> Result.map (fun project -> Command { project; command = given line.command }) (needs "project" line.project)
    | Hosts -> Ok Hosts
    | Connect ->
        let* target = Result.bind (needs "target" line.target) targeted in
        let* home =
          Option.fold ~none:(Ok None)
            ~some:(fun found -> Result.map Option.some (Result.map_error (fun (`Remote_home (Remote_home.Unsafe found)) -> malformed ("an unsafe remote home " ^ found)) (Remote_home.parse found)))
            (Option.join line.home)
        in
        let* jump = Result.bind (needs "jump" line.jump) (each targeted) in
        let* (Keyed given_env : string Derived.Keyed.t) = needs "env" line.env in
        let* env =
          each
            (fun (name, value) ->
              Result.map_error (fun (`Remote_variable (Remote_variable.Unsafe found)) -> malformed ("an unsafe remote variable " ^ found)) (Remote_variable.parse ~name ~value))
            given_env
        in
        let* trust = Result.map (function "accept_new" -> Cli.Accept_new | _ -> Known_hosts) (needs "trust" line.trust) in
        Ok (Connect { target; config = Option.join line.config; home; trust; jump; env })
    | Disconnect -> Result.map (fun host -> Disconnect { host }) (needs "which" line.which)
    | Stop -> Result.map (fun cores -> Stop (match cores with "keep" -> Keep_cores | _ -> End_cores)) (needs "cores" line.cores)
    | Files ->
        let* folder = needs "folder" line.folder in
        let* asked = Result.map_error (fun (`Derived (Derived.Misshapen | Unknown_case)) -> malformed "a file request this version does not know") (Files.request_of_json (given line.asked)) in
        Ok (Files { folder; asked })
    | Surroundings -> Result.map (fun under -> Surroundings { under }) (needs "folder" line.folder)
  in
  Ok { id = line.id; host = line.host; request }

let answer_to_json { answered; outcome } =
  (said_to_json
     (Result.fold
        ~ok:(fun result -> { id = answered; ok = Some (Derived.Foreign.taken result); error = None })
        ~error:(fun error -> { id = answered; ok = None; error = Some (Derived.Foreign.taken error) })
        outcome)
    :> Yojson.Safe.t)

let answer_of_json json =
  Result.map
    (fun { id; ok; error } ->
      { answered = id; outcome = Option.fold ~none:(Option.fold ~none:(Ok `Null) ~some:(fun error -> Error (Derived.Foreign.given error)) error) ~some:(fun ok -> Ok (Derived.Foreign.given ok)) ok })
    (Result.map_error (fun (`Derived _) -> `Control (Malformed "not an answer of this version")) (Derived.read said_of_json json))
