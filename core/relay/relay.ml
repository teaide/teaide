open Jsonkit.Primitives
open Lwt.Syntax

module Source = struct
  type t = { project : string; source : string; named : string }

  let prefix = "relay:"
  (** What follows the prefix. *)
  type said = { project : string; source : string } [@@deriving json]

  let make ~project source = { project; source; named = prefix ^ Yojson.Basic.to_string (said_to_json { project; source }) }

  let of_string text =
    match String.starts_with ~prefix text with
    | false -> None
    | true -> (
        match Derived.parsed said_of_json (String.sub text (String.length prefix) (String.length text - String.length prefix)) with
        | Ok { project; source } when project <> "" && source <> "" -> Some { project; source; named = text }
        | Ok _ | Error (`Derived _) -> None)

  let to_string source = source.named
end

module Command = struct
  (** A chat's own command, which may start a turn, or a hand on the project's browser, many a second. *)
  type t = Chat of Protocol.command | Browser of Protocol.command

  let of_protocol (command : Protocol.command) =
    match command with
    | Chat_say _ | Chat_new _ | Chat_start _ | Chat_place _ | Chat_model _ | Model_settings _ | Model_configure _ | Run_answer _ | Capability_answer _ | Goal_stop _ | Goal_continue _
    | Groom_step _ | Question_stop _ | Question_look _ | Question_skip _ | Agent_stop _ | Agent_retry _ | Decision_answer _ | Consent_answer _ | Consent_revoke _ | Trust_review _ | Trust_grant _ | Diff_accept _ | Diff_reject _
    | Diff_file_rule _ | Chat_edits_choose _ | Review_remark _ | Review_drop _ | Review_send _ | Conversation_set { setting = Set_deleted; _ }
    | Tool_call { integration = "agents"; tool = "chat_tree" | "chat_file" | "chat_search"; _ } ->
        Some (Chat command)
    | Browser_look _ | Browser_fit _ | Browser_open _ | Browser_input _ | Browser_go _ | Browser_copy _ | Browser_hand_back | Browser_hover _ | Browser_pick _ | Browser_pin _ | Browser_resolve _
    | Browser_logs | Browser_pins | Browser_forget _ ->
        Some (Browser command)
    | _ -> None

  let to_protocol = function Chat command | Browser command -> command
end

type socket = { post : Yojson.Safe.t -> unit Lwt.t; closed : unit Lwt.t; close : unit -> unit Lwt.t }

let wire (core : Projects.Core.t) ~heard =
  Lwt.map
    (function
      | Ok wire -> Ok { post = Node.Wire.post wire; closed = Node.Wire.closed wire; close = (fun () -> Node.Wire.close wire) }
      | Error (`Wire error) -> Error error)
    (Node.Wire.connect ~heard ~port:core.port ~token:core.token)

(** A page's socket to another project's core: still greeted, or answering. *)
type phase = Greeted | Answering

type link = { socket : socket; mutable phase : phase }

type t = {
  reach : string -> (Projects.Core.route, Protocol.problem) result Lwt.t;
  ready : string -> unit Lwt.t;
  connect : Projects.Core.t -> heard:(Protocol.reply -> unit) -> (socket, Node.Wire.error) result Lwt.t;
  here : Protocol.command -> unit Lwt.t;
  reply : Protocol.reply -> unit Lwt.t;
  links : (string, (link, Protocol.problem) result Lwt.t) Hashtbl.t;
  retrying : (string, unit) Hashtbl.t;  (** The projects whose watch waits for their core to answer again. *)
  mutable watched : Source.t list;
}

let opened ~reach ~ready ~connect ~here ~reply = { reach; ready; connect; here; reply; links = Hashtbl.create 4; retrying = Hashtbl.create 4; watched = [] }

let watching t project =
  Protocol.command_to_json
    (Source_watch { sources = List.filter_map (fun (source : Source.t) -> if source.project = project then Some source.source else None) t.watched })

let patience = Duration.of_seconds 30.
let pause = Duration.of_seconds 1.

let rec linked t project =
  let ready = "relay-ready" and refused report = Protocol.Relay_refused { project; report } in
  let answered (reply : Protocol.reply) =
    match reply with
    | Source_changed { source; value } ->
        Option.map
          (fun (watched : Source.t) -> Protocol.Source_changed { source = Source.to_string watched; value })
          (List.find_opt (fun (watched : Source.t) -> watched.project = project && watched.source = source) t.watched)
    | Tool_answered { call; _ } | Tool_refused { call; _ } when call = ready -> None
    | ( Problem _ | Info _ | Trust_asked _ | Chat_opened _ | Model_settings_read _ | Model_configured _ | Chat_model_changed _
         | Model_settings_refused _ | Tool_answered _ | Tool_refused _ | Browser_hit _ | Browser_picked _ | Browser_copied _ | Browser_logged _ ) as reply ->
        Some reply
    | Browser_frame frame -> Some (Browser_frame { frame with project = Some project })
    | Browser_pinned_all known -> Some (Browser_pinned_all { known with project = Some project })
    | _ -> None
  in
  let connected () =
    let* route = t.reach project in
    match route with
    | Error problem -> Lwt.return_error problem
    | Ok Here -> Lwt.return_error (refused "This chat is in the window's own project.")
    | Ok (There core) -> (
        let link = ref None and greeted, answering = Lwt.wait () in
        let heard (reply : Protocol.reply) =
          Option.iter
            (fun (link : link) ->
              match (link.phase, match reply with Tool_answered { call; _ } | Tool_refused { call; _ } -> Some call | _ -> None) with
              | Greeted, Some call when call = ready ->
                  link.phase <- Answering;
                  Lwt.wakeup_later answering ()
              | Greeted, (Some _ | None) -> ()
              | Answering, _ -> Option.iter (fun reply -> Lwt.async (fun () -> Lwt.catch (fun () -> t.reply reply) (fun _ -> Lwt.return_unit))) (answered reply))
            !link
        in
        let* socket = t.connect core ~heard in
        match socket with
        | Error (Unreachable report) -> Lwt.return_error (refused ("The project's TeaIDE stopped answering (" ^ report ^ "); TeaIDE keeps trying to reconnect."))
        | Error Closed -> Lwt.return_error (refused "The project's TeaIDE closed the link; TeaIDE keeps trying to reconnect.")
        | Error Silent -> Lwt.return_error (refused "The project's TeaIDE is running but does not answer; TeaIDE keeps trying to reconnect.")
        | Error (Refused status) -> Lwt.return_error (refused ("The project's TeaIDE refused the link (" ^ status ^ ")."))
        | Ok socket -> (
            let made = { socket; phase = Greeted } in
            link := Some made;
            Lwt.async (fun () ->
                let* () = socket.closed in
                Hashtbl.remove t.links project;
                Option.fold ~none:Lwt.return_unit
                  ~some:(fun _ -> Lwt.bind (Lwt_unix.sleep 1.) (fun () -> Lwt.catch (fun () -> rewatched t project) (fun _ -> Lwt.return_unit)))
                  (List.find_opt (fun (source : Source.t) -> source.project = project) t.watched));
            let* () = socket.post (Protocol.command_to_json (Tool_call { call = ready; integration = "agents"; tool = "waiting"; arguments = Derived.no_fields })) in
            let* () = Lwt.pick [ greeted; Lwt_unix.sleep 20. ] in
            match made.phase with
            | Answering -> Lwt.return_ok made
            | Greeted -> Lwt.map (fun () -> Error (refused "The core did not answer.")) (socket.close ())))
  in
  match Hashtbl.find_opt t.links project with
  | Some link -> link
  | None ->
      let link = connected () in
      Hashtbl.replace t.links project link;
      Lwt.on_success link (function
        | Ok _ -> ()
        | Error _ -> ( match Hashtbl.find_opt t.links project with Some found when found == link -> Hashtbl.remove t.links project | Some _ | None -> ()));
      link

and rewatched t project =
  let rec tried waited told =
    let* link = linked t project in
    match (link, List.find_opt (fun (source : Source.t) -> source.project = project) t.watched) with
    | Ok link, _ ->
        Hashtbl.remove t.retrying project;
        link.socket.post (watching t project)
    | Error _, None ->
        Hashtbl.remove t.retrying project;
        Lwt.return_unit
    | Error problem, Some _ when Duration.compare waited patience >= 0 ->
        let* () = match told with `Untold -> t.reply (Problem { problem }) | `Told -> Lwt.return_unit in
        let* () = Duration.sleep (Duration.of_seconds 5.) in
        tried waited `Told
    | Error _, Some _ ->
        let* () = Duration.sleep pause in
        tried (Duration.add waited pause) told
  in
  match Hashtbl.find_opt t.retrying project with
  | Some () -> Lwt.return_unit
  | None ->
      Hashtbl.replace t.retrying project ();
      tried Duration.zero `Untold

let watch t sources =
  let before = List.map (fun (source : Source.t) -> source.project) t.watched in
  t.watched <- sources;
  Lwt_list.iter_p
    (fun project ->
      match (List.find_opt (fun (source : Source.t) -> source.project = project) sources, Hashtbl.find_opt t.links project) with
      | Some _, (Some _ | None) -> rewatched t project
      | None, Some link -> Lwt.bind link (Result.fold ~ok:(fun link -> link.socket.post (watching t project)) ~error:(fun _ -> Lwt.return_unit))
      | None, None -> Lwt.return_unit)
    (List.sort_uniq String.compare (before @ List.map (fun (source : Source.t) -> source.project) sources))

let send t ~project command =
  let* () = match command with Command.Chat _ -> t.ready project | Browser _ -> Lwt.return_unit in
  let rec posted waited =
    let* link = linked t project in
    match link with
    | Ok link -> link.socket.post (Protocol.command_to_json (Command.to_protocol command))
    | Error problem when Duration.compare waited patience >= 0 -> t.reply (Problem { problem })
    | Error _ ->
        let* () = Duration.sleep pause in
        posted (Duration.add waited pause)
  in
  match Hashtbl.find_opt t.links project with
  | Some _ -> posted Duration.zero
  | None -> (
      let* route = t.reach project in
      match route with
      | Error problem -> t.reply (Problem { problem })
      | Ok Here -> t.here (Command.to_protocol command)
      | Ok (There _) -> posted Duration.zero)

let close t =
  t.watched <- [];
  let links = Hashtbl.fold (fun _ link links -> link :: links) t.links [] in
  Hashtbl.reset t.links;
  Lwt_list.iter_p (fun link -> Lwt.bind link (Result.fold ~ok:(fun link -> link.socket.close ()) ~error:(fun _ -> Lwt.return_unit))) links
