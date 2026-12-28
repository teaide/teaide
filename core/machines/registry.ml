open Lwt.Syntax
open Jsonkit.Primitives

(** A host as the daemon's [hosts] tells it, by the fields read here. *)
type host = {
  id : string option; [@option]
  state : string option; [@option]
  error : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

type hosts = { hosts : Derived.Foreign.t list option [@option] } [@@deriving of_json]

type state = Connecting | Connected of { mount : string } | Offline of { mount : string; why : string } | Failed of Node.Failure.t

type machine = {
  alias : string;
  target : string;
  path : string;
  access : Protocol.machine_access;
  key : string;
  state : state;
  asked : (string * int) list;
}

type wish = { host : string; path : string option; jump : string option; trust : Node.Cli.trust; access : Protocol.machine_access }

(** A machine as the registry holds it, with what changes while it is mounted. *)
type slot = {
  machine : machine;
  mutable now : state;
  mutable counted : (string * int) list;
  replaces : slot option;  (** The mounted machine this one takes the place of once it connects. *)
}

type t = { log : Log.t; session : Protocol.session_id; project : string; socket : string option; mounts : Servers.Mounts.t; mutable slots : slot list }

let view slot = { slot.machine with state = slot.now; asked = slot.counted }
let machines t = List.map view t.slots
let down alias = "the ssh link to " ^ alias ^ " is down; TeaIDE reconnects by itself"
let patience = Duration.of_seconds 30.
let mounted slot = match slot.now with Connected _ | Offline _ -> Some slot | Connecting | Failed _ -> slot.replaces
let shared access = match (access : Protocol.machine_access) with Machine_reads -> Servers.Mounts.Reads | Machine_writes -> Writes

let handle_of alias =
  let words =
    List.rev
      (List.filter (fun word -> word <> "")
         (String.fold_left
            (fun words c ->
              match (c, words) with
              | ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9'), word :: rest -> (word ^ String.make 1 c) :: rest
              | _, words -> "" :: words)
            [ "" ] alias))
  in
  let camel = String.concat "" (List.mapi (fun at word -> match at with 0 -> String.lowercase_ascii word | _ -> String.capitalize_ascii (String.lowercase_ascii word)) words) in
  match (camel, String.length camel > 0 && camel.[0] >= 'a' && camel.[0] <= 'z') with
  | ("" | "steer" | "layer" | "ui"), _ | _, false -> "machine" ^ String.capitalize_ascii camel
  | _, true -> camel

let mounted_as alias =
  match Tools.place ("/" ^ alias) with
  | `Root name when not (List.mem name [ "steer"; "layer"; "ui" ]) -> name
  | `Root _ | `Project ->
      "machine-"
      ^ String.map (function ('a' .. 'z' | '0' .. '9' | '-' | '_' | '.') as c -> c | 'A' .. 'Z' as c -> Char.lowercase_ascii c | _ -> '-') alias

let answered_by t slot ~caller:_ request =
  let kind =
    match (request : Scheme.request) with
    | List _ -> "list"
    | Read _ -> "read"
    | Stat _ -> "stat"
    | Search _ -> "search"
    | Write _ -> "write"
    | Remove _ -> "remove"
    | Commit _ -> "commit"
    | Run _ -> "run"
  in
  slot.counted <- (kind, 1 + Option.value ~default:0 (List.assoc_opt kind slot.counted)) :: List.remove_assoc kind slot.counted;
  Option.fold
    ~none:(Lwt.return (Scheme.Unavailable (Node.Failure.explained No_daemon)))
    ~some:(fun socket ->
      Lwt.pick
        [
          Lwt.map (fun () -> Scheme.Unavailable (slot.machine.alias ^ " did not answer in " ^ Duration.said patience)) (Duration.sleep patience);
          Lwt.map
            (function
              | Ok json ->
                  Result.fold ~ok:Fun.id ~error:(fun (`Derived (Derived.Misshapen | Unknown_case)) -> Scheme.Unavailable ("a garbled answer from " ^ slot.machine.alias)) (Node.Files.response_of_json json)
              | Error json -> (
                  match Node.Fault.code json with
                  | Some Bad_request -> Scheme.Unsupported
                  | Some Host_offline -> Unavailable (down slot.machine.alias)
                  | _ -> Unavailable (Node.Failure.explained (Node.Failure.of_json ~host:slot.machine.alias json))))
            (Node.Client.request ~socket ~host:slot.machine.key (Files { folder = slot.machine.path; asked = request }));
        ])
    t.socket

let create ?(every = Duration.of_seconds 2.) log ~session ~project ~socket mounts =
  let t = { log; session; project; socket; mounts; slots = [] } in
  let rec watch () =
    let* () = Duration.sleep every in
    let* () =
      match (t.socket, List.filter (fun slot -> match slot.now with Connected _ | Offline _ -> true | Connecting | Failed _ -> false) t.slots) with
      | None, _ | _, [] -> Lwt.return_unit
      | Some socket, watched ->
          Lwt.map
            (fun answered ->
              let hosts =
                List.filter_map
                  (fun host -> Result.to_option (Derived.Foreign.read host_of_json host))
                  (Result.fold ~ok:(fun json -> Option.value ~default:[] (Option.join (Result.to_option (Result.map (fun (listed : hosts) -> listed.hosts) (Derived.read hosts_of_json json))))) ~error:(fun _ -> []) answered)
              in
              List.iter
                (fun slot ->
                  let found = List.find_opt (fun (host : host) -> host.id = Some slot.machine.key) hosts in
                  let mount = mounted_as slot.machine.alias in
                  match (Option.bind found (fun (host : host) -> host.state), slot.now) with
                  | Some "connected", Offline _ -> Servers.Mounts.mounted t.mounts ~name:mount ~handle:(handle_of slot.machine.alias) (shared slot.machine.access) ~heard:ignore (Answering (answered_by t slot))
                  | Some "connected", (Connected _ | Connecting | Failed _) -> ()
                  | state, (Connected _ | Offline _ | Connecting | Failed _) ->
                      Servers.Mounts.mounted t.mounts ~name:mount ~handle:(handle_of slot.machine.alias) (shared slot.machine.access) ~heard:ignore
                        (Stopped
                           (match state with
                           | Some ("reconnecting" | "connecting") -> down slot.machine.alias
                           | Some "failed" ->
                               Option.fold ~none:(down slot.machine.alias)
                                 ~some:(fun error -> Node.Failure.explained (Node.Failure.of_json ~host:slot.machine.alias (Derived.Foreign.given error)))
                                 (Option.bind found (fun (host : host) -> host.error))
                           | Some _ | None -> "this machine's daemon holds no connection to " ^ slot.machine.alias)))
                (List.filter (fun slot -> List.memq slot t.slots) watched))
            (Duration.timeout patience ~late:(Error (Node.Client.unreachable ("no answer in " ^ Duration.said patience))) (Node.Client.request ~socket Hosts))
    in
    watch ()
  in
  Lwt.async (fun () -> Lwt.catch watch (fun _ -> Lwt.return_unit));
  t

let connect t (wish : wish) =
  let refused code report = Lwt.return_error (`Machine (Node.Failure.Refused { code = Derived.Word.said Node.Fault.Code.to_json code; report })) in
  match
    ( Node.Target.parse wish.host,
      Option.fold ~none:(Ok []) ~some:(fun jump -> Result.map (fun hop -> [ hop ]) (Node.Target.parse jump)) (Option.bind wish.jump (function "" -> None | jump -> Some jump)) )
  with
  | Error _, _ -> refused Bad_target (wish.host ^ " is not user@host, user@host:port or an ssh alias")
  | _, Error _ -> refused Bad_jump (Option.value ~default:"" wish.jump ^ " is not a host to jump through")
  | Ok target, Ok jump -> (
      let alias = Node.Target.host_text target and key = Node.Target.key target in
      let mount = mounted_as alias and handle = handle_of alias in
      let path = Option.value ~default:"~" (List.find_map Fun.id [ Option.bind wish.path (function "" -> None | path -> Some path); target.path ]) in
      match
        ( t.socket,
          List.exists (fun slot -> (mounted_as slot.machine.alias = mount || handle_of slot.machine.alias = handle) && slot.machine.alias <> alias) t.slots )
      with
      | None, _ -> Lwt.return_error (`Machine Node.Failure.No_daemon)
      | _, true -> refused Name_taken ("/" ^ mount ^ " is another machine's mount already")
      | Some socket, false -> (
          match List.mem mount (Servers.Mounts.named t.mounts) && not (List.exists (fun slot -> slot.machine.alias = alias) t.slots) with
          | true -> refused Name_taken ("/" ^ mount ^ " is an app's mount already")
          | false -> (
              let previous = List.find_opt (fun slot -> slot.machine.alias = alias) t.slots in
              let slot =
                {
                  machine = { alias; target = Node.Target.to_string target; path; access = wish.access; key; state = Connecting; asked = [] };
                  now = Connecting;
                  counted = [];
                  replaces = Option.bind previous mounted;
                }
              in
              let ended outcome =
                let keys = List.sort_uniq String.compare (key :: Option.to_list (Option.map (fun slot -> slot.machine.key) previous)) in
                let unheld = List.filter (fun key -> not (List.exists (fun slot -> slot.machine.key = key) t.slots)) keys in
                Lwt.map (fun () -> outcome) (Lwt_list.iter_p (fun host -> Lwt.map ignore (Node.Client.request ~socket (Disconnect { host }))) unheld)
              in
              t.slots <- List.filter (fun known -> known.machine.alias <> alias) t.slots @ [ slot ];
              let* answered =
                Node.Client.request ~socket
                  (Connect { target; config = None; home = None; trust = wish.trust; jump; env = [] })
              in
              match (List.memq slot t.slots, answered) with
              | false, Ok _ ->
                  Lwt.bind (refused Disconnected (alias ^ " was disconnected or connected again before it answered")) ended
              | false, Error json -> ended (Error (`Machine (Node.Failure.of_json ~host:alias json)))
              | true, Error json ->
                  let failure = Node.Failure.of_json ~host:alias json in
                  slot.now <- Failed failure;
                  Option.iter (fun earlier -> t.slots <- List.map (fun known -> if known == slot then earlier else known) t.slots) slot.replaces;
                  ended (Error (`Machine failure))
              | true, Ok _ ->
                  let heard (state : Servers.Mounts.state) =
                    slot.now <- (match state with Online -> Connected { mount = "/" ^ mount } | Offline why -> Offline { mount = "/" ^ mount; why });
                    ignore
                      (Log.append t.log ~session:t.session
                         (match state with
                         | Online -> Mount_online { mount; widget = None }
                         | Offline why -> Mount_offline { mount; widget = None; why }))
                  in
                  Servers.Mounts.unmounted t.mounts ~name:mount;
                  Servers.Mounts.mounted t.mounts ~name:mount ~handle (shared wish.access) ~heard (Answering (answered_by t slot));
                  ignore
                    (Log.append t.log ~session:t.session
                       (Machine_connected { machine = alias; target = slot.machine.target; path; mount = "/" ^ mount; access = wish.access }));
                  ended (Ok (view slot)))))

let disconnect t named =
  match List.find_opt (fun slot -> slot.machine.alias = named || slot.machine.key = named || mounted_as slot.machine.alias = named || handle_of slot.machine.alias = named) t.slots with
  | None -> Lwt.return_error (`Machine (Node.Failure.Refused { code = Derived.Word.said Node.Fault.Code.to_json Unknown_machine; report = named ^ " is not connected from here" }))
  | Some slot ->
      t.slots <- List.filter (fun known -> known != slot) t.slots;
      let held = mounted slot in
      Option.iter
        (fun held ->
          Servers.Mounts.unmounted t.mounts ~name:(mounted_as held.machine.alias);
          ignore (Log.append t.log ~session:t.session (Machine_disconnected { machine = held.machine.alias })))
        held;
      Option.fold ~none:(Lwt.return_ok ())
        ~some:(fun socket ->
          let keys = List.sort_uniq String.compare (slot.machine.key :: Option.to_list (Option.map (fun held -> held.machine.key) held)) in
          Lwt.map Result.ok (Lwt_list.iter_p (fun host -> Lwt.map ignore (Node.Client.request ~socket (Disconnect { host }))) keys))
        t.socket

let known t =
  Known.gathered
    ~home:(Option.value ~default:"/" (Sys.getenv_opt "HOME"))
    ~project:t.project
    ~connected:
      (List.filter_map
         (fun (event : Protocol.event) ->
           match event.body with
           | Machine_connected { machine; target; _ } ->
               Some (machine, Result.fold ~ok:Node.Target.host_text ~error:(fun _ -> machine) (Node.Target.parse target))
           | _ -> None)
         (Log.since t.log 0))

type access = Reads [@name "reads"] | Writes [@name "writes"] [@@deriving json, jsonschema] [@@compact_variants]

(** A machine as a caller reads it: where it is mounted while it is, and why it is not reached. *)
type told = {
  alias : string;
  target : string;
  path : string;
  access : access;
  host : string;
  state : string;
  mount : string option; [@option] [@drop_default]
  handle : string option; [@option] [@drop_default]
  why : string option; [@option] [@drop_default]
  failure : Node.Failure.t option; [@option] [@drop_default]
  asked : int Derived.Keyed.t;  (** How many of each request its mount sent. *)
}
[@@deriving to_json]

type connecting = {
  host : Derived.Words.t; [@description "An ssh alias, user@host or user@host:port."]
  path : string option; [@option] [@description "The folder there; the home folder when left out."]
  jump : string option; [@option] [@description "A host to jump through (ssh -J), besides any ProxyJump of the ssh config."]
  accept_new : Node.Cli.accept_new option;
      [@option] [@description "yes to trust a host key never seen before (ssh's accept-new); never a changed one."]
  access : access option; [@option] [@description "reads (the default) or writes: writes reach the machine only through a review the person accepts."]
}
[@@deriving json, jsonschema]

(** The same call as an agent makes it: with no host, the person names the machine. *)
type approach = { host : string option; [@option] path : string option; [@option] access : access option [@option] } [@@deriving of_json]

type disconnecting = { machine : Derived.Words.t [@description "The machine's alias or mount."] } [@@deriving json, jsonschema]
type disconnected = { disconnected : string } [@@deriving to_json]
type listed = { machines : told list } [@@deriving to_json]
type resolving = { hosts : Resolved.t list } [@@deriving to_json]

let granted = function Some Writes -> Protocol.Machine_writes | Some Reads | None -> Machine_reads

let approached arguments =
  Result.map
    (fun { host; path; access } ->
      let said = Fun.flip Option.bind (function "" -> None | text -> Some text) in
      (said host, said path, granted access))
    (Integration.Refusal.given "connect" { schema = connecting_jsonschema; of_json = approach_of_json } arguments)

let told (machine : machine) =
  let state, mount, why, failure =
    match machine.state with
    | Connecting -> ("connecting", None, None, None)
    | Connected { mount } -> ("connected", Some mount, None, None)
    | Offline { mount; why } -> ("offline", Some mount, Some why, None)
    | Failed failure -> ("failed", None, Some (Node.Failure.explained failure), Some failure)
  in
  {
    alias = machine.alias;
    target = machine.target;
    path = machine.path;
    access = (match machine.access with Machine_reads -> Reads | Machine_writes -> Writes);
    host = machine.key;
    state;
    mount;
    handle = Option.map (fun _ -> handle_of machine.alias) mount;
    why;
    failure;
    asked = Keyed (List.sort compare machine.asked);
  }

let to_json machine : Yojson.Safe.t = (told_to_json (told machine) :> Yojson.Safe.t)

let host t hub =
  let answered to_json = Result.fold ~ok:(fun found -> Ok (to_json found)) ~error:(fun (`Machine failure) -> Error (Node.Failure.to_json failure :> Yojson.Safe.t)) in
  Result.bind
    (Integration.Hub.host hub ~name:"machines" ~title:"Machines" ~category:"TeaIDE"
       ~changed:(fun () -> fst (Lwt.wait ()))
       [
         Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Ssh_aliases) ~name:"known"
           ~about:
             "The places your own ssh knows, to connect to by name: Host aliases of ~/.ssh/config, machines connected before and \
              the project's git remotes over ssh. Aliases only: never the address a Host reaches, a user, a key or known_hosts."
           Reads Derived.nothing
           (fun () ~given:_ -> Lwt.return_ok (Known.said (known t) :> Yojson.Safe.t));
         Integration.Hub.typed
           ~touches:(Fun.const Integration.Touch.Ssh_hosts)
           ~name:"ssh_hosts"
           ~about:
             "Every Host of ~/.ssh/config as ssh -G resolves it: the user, the address, the port, the hosts it jumps through \
              and the key file it uses. It reads the person's ssh config, so it asks the person first."
           Reads Derived.nothing
           (fun () ~given:_ ->
             Lwt.map
               (fun hosts -> Ok (resolving_to_json { hosts } :> Yojson.Safe.t))
               (Resolved.all ~home:(Option.value ~default:"/" (Sys.getenv_opt "HOME"))));
         Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"list" ~about:"The machines connected from here: where each stands, the folder it serves and the mount it is in." Reads Derived.nothing
           (fun () ~given:_ -> Lwt.return_ok (listed_to_json { machines = List.map told (machines t) } :> Yojson.Safe.t));
       ])
    (fun () ->
      Integration.Hub.host hub ~name:"machine" ~title:"Machine" ~category:"TeaIDE"
        ~changed:(fun () -> fst (Lwt.wait ()))
        [
          Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"connect"
            ~about:
              "Connects to a machine over the person's own ssh and mounts a folder there as /<name>, for agents to read, and to write \
               through review. Answers the mount; never a key, a password or a token."
            Changes
            { schema = connecting_jsonschema; of_json = connecting_of_json }
            (fun { host; path; jump; accept_new; access } ~given:_ ->
              Lwt.map (answered to_json) (connect t { host = (host :> string); path; jump; trust = Node.Cli.trusting accept_new; access = granted access }));
          Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"disconnect" ~about:"Unmounts a machine and drops its ssh connection; its daemon and agents keep running there." Changes
            { schema = disconnecting_jsonschema; of_json = disconnecting_of_json }
            (fun { machine } ~given:_ ->
              Lwt.map
                (answered (fun () -> (disconnected_to_json { disconnected = (machine :> string) } :> Yojson.Safe.t)))
                (disconnect t (machine :> string)));
        ])
