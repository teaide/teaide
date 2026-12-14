open Lwt.Syntax

type state = Connecting | Connected of { mount : string } | Offline of { mount : string; why : string } | Failed of Failure.t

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
type slot = { machine : machine; mutable now : state; mutable counted : (string * int) list }

type t = { log : Log.t; session : Protocol.session_id; project : string; socket : string option; mounts : Servers.Mounts.t; mutable slots : slot list }

let view slot = { slot.machine with state = slot.now; asked = slot.counted }
let machines t = List.map view t.slots
let down alias = "the ssh link to " ^ alias ^ " is down; TeaIDE reconnects by itself"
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
    ~none:(Lwt.return (Scheme.Unavailable (Failure.explained No_daemon)))
    ~some:(fun socket ->
      Lwt.pick
        [
          Lwt.map (fun () -> Scheme.Unavailable (slot.machine.alias ^ " did not answer in 30 s")) (Lwt_unix.sleep 30.);
          Lwt.map
            (function
              | Ok json ->
                  Result.fold ~ok:Fun.id ~error:(fun (`Derived (Derived.Misshapen | Unknown_case)) -> Scheme.Unavailable ("a garbled answer from " ^ slot.machine.alias)) (Node.Files.response_of_json json)
              | Error json -> (
                  match Node.Control.code json with
                  | "bad_request" -> Scheme.Unsupported
                  | "host_offline" -> Unavailable (down slot.machine.alias)
                  | _ -> Unavailable (Failure.explained (Failure.of_json ~host:slot.machine.alias json))))
            (Node.Client.request ~socket ~host:slot.machine.key (Files { folder = slot.machine.path; asked = request }));
        ])
    t.socket

let create log ~session ~project ~socket mounts =
  let t = { log; session; project; socket; mounts; slots = [] } in
  let rec watch () =
    let* () = Lwt_unix.sleep 2. in
    let* () =
      match (t.socket, List.filter (fun slot -> match slot.now with Connected _ | Offline _ -> true | Connecting | Failed _ -> false) t.slots) with
      | None, _ | _, [] -> Lwt.return_unit
      | Some socket, watched ->
          Lwt.map
            (fun answered ->
              let hosts = match answered with Ok json -> (match Yojson.Safe.Util.member "hosts" json with `List hosts -> hosts | _ -> []) | Error _ -> [] in
              List.iter
                (fun slot ->
                  let found = List.find_opt (fun host -> Yojson.Safe.Util.member "id" host = `String slot.machine.key) hosts in
                  let mount = mounted_as slot.machine.alias in
                  match (Option.map (fun host -> Yojson.Safe.Util.member "state" host) found, slot.now) with
                  | Some (`String "connected"), Offline _ -> Servers.Mounts.mounted t.mounts ~name:mount ~handle:(handle_of slot.machine.alias) (shared slot.machine.access) ~heard:ignore (Answering (answered_by t slot))
                  | Some (`String "connected"), (Connected _ | Connecting | Failed _) -> ()
                  | state, (Connected _ | Offline _ | Connecting | Failed _) ->
                      Servers.Mounts.mounted t.mounts ~name:mount ~handle:(handle_of slot.machine.alias) (shared slot.machine.access) ~heard:ignore
                        (Stopped
                           (match state with
                           | Some (`String ("reconnecting" | "connecting")) -> down slot.machine.alias
                           | Some (`String "failed") ->
                               Option.fold ~none:(down slot.machine.alias)
                                 ~some:(fun host -> Failure.explained (Failure.of_json ~host:slot.machine.alias (Yojson.Safe.Util.member "error" host)))
                                 found
                           | Some _ | None -> "this machine's daemon holds no connection to " ^ slot.machine.alias)))
                watched)
            (Node.Client.request ~socket Hosts)
    in
    watch ()
  in
  Lwt.async (fun () -> Lwt.catch watch (fun _ -> Lwt.return_unit));
  t

let connect t (wish : wish) =
  let refused code report = Lwt.return_error (`Machine (Failure.Refused { code; report })) in
  match
    ( Node.Target.parse wish.host,
      Option.fold ~none:(Ok []) ~some:(fun jump -> Result.map (fun hop -> [ hop ]) (Node.Target.parse jump)) (Option.bind wish.jump (function "" -> None | jump -> Some jump)) )
  with
  | Error _, _ -> refused "bad_target" (wish.host ^ " is not user@host, user@host:port or an ssh alias")
  | _, Error _ -> refused "bad_jump" (Option.value ~default:"" wish.jump ^ " is not a host to jump through")
  | Ok target, Ok jump -> (
      let alias = Node.Target.host_text target and key = Node.Target.key target in
      let mount = mounted_as alias and handle = handle_of alias in
      let path = Option.value ~default:"~" (List.find_map Fun.id [ Option.bind wish.path (function "" -> None | path -> Some path); target.path ]) in
      match
        ( t.socket,
          List.exists (fun slot -> (mounted_as slot.machine.alias = mount || handle_of slot.machine.alias = handle) && slot.machine.alias <> alias) t.slots )
      with
      | None, _ -> Lwt.return_error (`Machine Failure.No_daemon)
      | _, true -> refused "name_taken" ("/" ^ mount ^ " is another machine's mount already")
      | Some socket, false -> (
          match List.mem mount (Servers.Mounts.named t.mounts) && not (List.exists (fun slot -> slot.machine.alias = alias) t.slots) with
          | true -> refused "name_taken" ("/" ^ mount ^ " is an app's mount already")
          | false -> (
              let slot =
                {
                  machine = { alias; target = Node.Target.to_string target; path; access = wish.access; key; state = Connecting; asked = [] };
                  now = Connecting;
                  counted = [];
                }
              in
              t.slots <- List.filter (fun known -> known.machine.alias <> alias) t.slots @ [ slot ];
              let* answered =
                Node.Client.request ~socket
                  (Connect { target; config = None; home = None; trust = wish.trust; jump; env = [] })
              in
              match answered with
              | Error json ->
                  let failure = Failure.of_json ~host:alias json in
                  slot.now <- Failed failure;
                  Lwt.return_error (`Machine failure)
              | Ok _ ->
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
                  Lwt.return_ok (view slot))))

let disconnect t named =
  match List.find_opt (fun slot -> slot.machine.alias = named || slot.machine.key = named || mounted_as slot.machine.alias = named || handle_of slot.machine.alias = named) t.slots with
  | None -> Lwt.return_error (`Machine (Failure.Refused { code = "unknown_machine"; report = named ^ " is not connected from here" }))
  | Some slot ->
      t.slots <- List.filter (fun known -> known != slot) t.slots;
      (match slot.now with
      | Connected _ | Offline _ ->
          Servers.Mounts.unmounted t.mounts ~name:(mounted_as slot.machine.alias);
          ignore (Log.append t.log ~session:t.session (Machine_disconnected { machine = slot.machine.alias }))
      | Connecting | Failed _ -> ());
      Option.fold ~none:(Lwt.return_ok ())
        ~some:(fun socket -> Lwt.map (fun _ -> Ok ()) (Node.Client.request ~socket (Disconnect { host = slot.machine.key })))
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

let to_json machine =
  `Assoc
    ([
       ("alias", `String machine.alias);
       ("target", `String machine.target);
       ("path", `String machine.path);
       ("access", `String (match machine.access with Machine_reads -> "reads" | Machine_writes -> "writes"));
       ("host", `String machine.key);
     ]
    @ (match machine.state with
      | Connecting -> [ ("state", `String "connecting") ]
      | Connected { mount } -> [ ("state", `String "connected"); ("mount", `String mount); ("handle", `String (handle_of machine.alias)) ]
      | Offline { mount; why } -> [ ("state", `String "offline"); ("mount", `String mount); ("handle", `String (handle_of machine.alias)); ("why", `String why) ]
      | Failed failure -> [ ("state", `String "failed"); ("why", `String (Failure.explained failure)); ("failure", Failure.to_json failure) ])
    @ [ ("asked", `Assoc (List.map (fun (kind, count) -> (kind, `Int count)) (List.sort compare machine.asked))) ])

let host t hub =
  let schema properties required =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc (List.map (fun (key, about) -> (key, `Assoc [ ("type", `String "string"); ("description", `String about) ])) properties));
        ("required", `List (List.map (fun key -> `String key) required));
      ]
  in
  let tool name about (access : Integration.Client.access) properties required serve : Integration.Hub.served =
    { tool = { name; about; access; schema = schema properties required; answer = None }; serve }
  in
  let text key arguments = match Yojson.Safe.Util.member key arguments with `String "" -> None | `String value -> Some value | _ -> None in
  let failed (`Machine failure) = Failure.to_json failure in
  Result.bind
    (Integration.Hub.host hub ~name:"machines" ~title:"Machines" ~category:"TeaIDE"
       ~changed:(fun () -> fst (Lwt.wait ()))
       [
         tool "known"
           "The places your own ssh knows, to connect to: Host aliases of ~/.ssh/config, plain names of ~/.ssh/known_hosts, \
            machines connected before and the project's git remotes over ssh. Aliases and host names only."
           Reads [] [] (fun _ -> Lwt.return_ok (`Assoc [ ("known", `List (List.map Known.to_json (known t))) ]));
         tool "list" "The machines connected from here: where each stands, the folder it serves and the mount it is in."
           Reads [] [] (fun _ -> Lwt.return_ok (`Assoc [ ("machines", `List (List.map to_json (machines t))) ]));
       ])
    (fun () ->
      Integration.Hub.host hub ~name:"machine" ~title:"Machine" ~category:"TeaIDE"
        ~changed:(fun () -> fst (Lwt.wait ()))
        [
          tool "connect"
            "Connects to a machine over the person's own ssh and mounts a folder there as /<name>, for agents to read, and to write \
             through review. Answers the mount; never a key, a password or a token."
            Changes
            [
              ("host", "An ssh alias, user@host or user@host:port.");
              ("path", "The folder there; the home folder when left out.");
              ("jump", "A host to jump through (ssh -J), besides any ProxyJump of the ssh config.");
              ("accept_new", "yes to trust a host key never seen before (ssh's accept-new); never a changed one.");
              ("access", "reads (the default) or writes: writes reach the machine only through a review the person accepts.");
            ]
            [ "host" ]
            (fun arguments ->
              Option.fold
                ~none:(Lwt.return_error (Node.Control.failure "missing_argument" [ ("argument", `String "host") ]))
                ~some:(fun host ->
                  Lwt.map
                    (Result.fold ~ok:(fun machine -> Ok (to_json machine)) ~error:(fun error -> Error (failed error)))
                    (connect t
                       {
                         host;
                         path = text "path" arguments;
                         jump = text "jump" arguments;
                         trust = (match text "accept_new" arguments with Some ("yes" | "true") -> Accept_new | Some _ | None -> Known_hosts);
                         access = (match text "access" arguments with Some "writes" -> Machine_writes | Some _ | None -> Machine_reads);
                       }))
                (text "host" arguments));
          tool "disconnect" "Unmounts a machine and drops its ssh connection; its daemon and agents keep running there." Changes
            [ ("machine", "The machine's alias or mount.") ]
            [ "machine" ]
            (fun arguments ->
              Option.fold
                ~none:(Lwt.return_error (Node.Control.failure "missing_argument" [ ("argument", `String "machine") ]))
                ~some:(fun machine -> Lwt.map (Result.fold ~ok:(fun () -> Ok (`Assoc [ ("disconnected", `String machine) ])) ~error:(fun error -> Error (failed error))) (disconnect t machine))
                (text "machine" arguments));
        ])
