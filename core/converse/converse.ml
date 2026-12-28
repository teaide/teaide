open Jsonkit.Primitives
open Lwt.Syntax

type listing = Current [@name "current"] | Pinned [@name "pinned"] | Archived [@name "archived"] | Shared [@name "shared"] | All [@name "all"]
[@@deriving json, jsonschema] [@@compact_variants]

type selection = { query : string option; listing : listing; worktree : string option; branch : string option; limit : int }

type posted = {
  conversation : Protocol.conversation_id;
  turn : string;
  answer : (Agents.answered, Protocol.question_fault) result Lwt.t;
}

type machine = { data : string; config : string; general : string; registered : unit -> string list }

(** Why a project's core did not open: the project's name, the cause and the report behind it. *)
type unopened = { named : string; cause : Protocol.unopened_cause; report : string }

(** The models that had a turn's words, and whether one waits for the turn to end to go on with them. *)
type onward = { had : Protocol.configured_model list; next : string option }

type t = {
  log : Log.t;
  project : string;
  home : string;
  here : string;  (** The worktree the core runs in, relative to the main checkout. *)
  identity : Chat.Home.identity;
  store : Chat.Store.t;
  agents : Agents.t;
  hub : Integration.Hub.t;
  mutable secrets : float * Chat.Redaction.secret list;
  mutable index : (int * Chat.Index.t) option;  (** The search index and the store version it was built at. *)
  session : Protocol.session_id;
  machine : machine;
  this : Projects.Project.t;  (** The project this core runs. *)
  opening : (string, (Projects.Core.route, unopened) result Lwt.t) Hashtbl.t;
  grooming : Grooming.t;
  called : (string, Agents.grooming * Chat.Author.t) Hashtbl.t;  (** Grooms a running turn asked for, by its turn, with the owner of the models: each begins once the turn has answered. *)
  models : (string, onward) Hashtbl.t;  (** Turns whose model the person changed in them. *)
  mutable releasing : Protocol.session_ref list;  (** Held first messages being sent now. *)
  sending : Lwt_mutex.t;  (** Held while a review goes to GitHub. *)
  pulls : (string * string, (Protocol.chat_change list * int) Lwt.t) Hashtbl.t;  (** The files between two commits, which never change. *)
  turns : (Protocol.conversation_id, Lwt_mutex.t) Hashtbl.t;  (** Held while a chat's turn begins: a chat has one turn at a time. *)
}

(** Where a posted turn goes: the first turn of a new conversation, or a follow-up in one with its earlier turns. *)
type destination = Opening of Chat.Ulid.t | Following of Chat.Conversation.t

(** How a chat comes into a project: new there, or moved there by the model or the person, with the words it goes on with. *)
type arrival = Born | Brought of { by : Protocol.chat_mover; handed : handed option }

(** Words a move hands to the project, and the thread's turn they take back when a question asked them. *)
and handed = { message : Projects.Places.message; taken : Chat.Ulid.t option }

(** The words a turn answers: said with the turn, or a turn of the thread already, said before the chat moved. *)
type words = Saying | Said_before of Chat.Ulid.t

(** Why a turn did not begin: the chat's last one has not ended yet, or a problem to tell. *)
type unbegun = Under_way | Refused of Protocol.problem

let now () = Instant.to_ms (Instant.now ())

let create log ~session ~project ~machine ~agents ~hub =
  let home = Chat.Home.resolve project in
  let here = Result.fold ~ok:(fun (place : Chat.Event.place) -> place.worktree) ~error:(fun (`Event _) -> ".") (Chat.Home.place ~home project) in
  Result.bind (Chat.Home.identity ~home) (fun identity ->
      Result.bind
        (Result.map_error (fun (`Project path) -> `Home (Chat.Home.Unreadable { path; report = "not a folder" })) (Projects.Project.of_folder ~general:machine.general project))
        (fun this ->
      Result.map
        (fun store ->
          {
            log;
            project;
            home;
            here;
            identity;
            store;
            agents;
            hub;
            secrets = (0., []);
            index = None;
            session;
            machine;
            this;
            opening = Hashtbl.create 4;
            grooming = Grooming.create log ~session ~project ~agents;
            called = Hashtbl.create 4;
            models = Hashtbl.create 4;
            releasing = [];
            sending = Lwt_mutex.create ();
            pulls = Hashtbl.create 4;
            turns = Hashtbl.create 4;
          })
        (Chat.Store.open_ ~home)))

let person t (Protocol.Person_id id) ~name ~colour = Chat.Author.person ~key:(Chat.Ulid.to_string t.identity.checkout ^ ":" ^ id) ~name ~colour

let unwritable = function
  | `Store (Chat.Store.Unwritable { path; report } | Unreadable { path; report }) -> Protocol.Threads_unwritable { path; report }

let migrate t ~asker =
  let fresh = Chat.Ledger.unknown (Chat.Store.ledger t.store) (Chat.Migration.events ~identity:t.identity ~asker (Log.since t.log 0)) in
  Result.map_error unwritable (Result.map (fun () -> List.length fresh) (Chat.Store.record t.store fresh))

let event t ~author conversation change : Chat.Event.t =
  { id = Chat.Ulid.fresh ~time:(now ()); conversation; stamp = Chat.Store.stamp t.store; author; change }

let open_questions t =
  List.fold_left
    (fun open_ (event : Protocol.event) ->
      match event.body with
      | Question_asked { question; conversation; turn; _ } -> (question, Option.bind conversation (fun conversation -> Option.map (fun turn -> (conversation, turn)) turn)) :: open_
      | Question_helped { question; helpers } ->
          List.concat_map
            (fun ((known, _) as left) -> left :: (if known = question then List.map (fun (begun : Protocol.helper_begun) -> (begun.helper, None)) helpers else []))
            open_
      | Question_answered { question; _ } | Question_failed { question; _ } -> List.remove_assoc question open_
      | _ -> open_)
    [] (Log.since t.log 0)

let cut_off t =
  let fault = Protocol.Ask_stopped { cause = Core_restarted } in
  let left = List.rev (open_questions t) in
  let unanswered (Protocol.Conversation_id key, turn) =
    Option.bind
      (Option.bind (Result.to_option (Chat.Ulid.of_string key)) (Chat.Ledger.conversation (Chat.Store.ledger t.store)))
      (fun (conversation : Chat.Conversation.t) ->
        let said = List.find_opt (fun (known : Chat.Conversation.turn) -> String.equal (Chat.Ulid.to_string known.id) turn) conversation.turns in
        let replied (said : Chat.Conversation.turn) =
          List.exists
            (fun (known : Chat.Conversation.turn) ->
              match known.turn with Answered { reply_to; _ } | Unanswered { reply_to; _ } -> reply_to = said.id | Said _ | Moved _ | Acted _ -> false)
            conversation.turns
        in
        Option.bind said (fun said ->
            match replied said with
            | true -> None
            | false -> Some (event t ~author:(Chat.Author.assistant ~model:"Ask") conversation.id (Turn { turn = Unanswered { reply_to = said.id; fault }; quoted = None }))))
  in
  List.iter (fun (question, _) -> ignore (Log.append t.log ~session:t.session (Question_failed { question; fault }))) left;
  Result.map_error unwritable (Chat.Store.record t.store (List.filter_map unanswered (List.sort_uniq compare (List.filter_map snd left))))

let placed t ~author conversation =
  Result.to_list
    (Result.map (fun place -> event t ~author conversation (Placed { project = t.identity.project; place })) (Chat.Home.place ~home:t.home t.project))

let found t (Protocol.Conversation_id key as id) =
  match Result.map (Chat.Ledger.conversation (Chat.Store.ledger t.store)) (Chat.Ulid.of_string key) with
  | Ok (Some ({ fate = Live; _ } as conversation)) -> Ok conversation
  | Ok (Some { fate = Deleted | Hidden; _ }) -> Error (Protocol.Conversation_gone { conversation = id })
  | Ok None | Error (`Ulid _) -> Error (Protocol.Conversation_not_found { conversation = id })

let secrets t =
  let stamp, known = t.secrets in
  if Unix.gettimeofday () -. stamp < 60. then Lwt.return known
  else
    let+ given = Integration.Hub.secrets t.hub in
    let known = List.filter_map Chat.Redaction.secret given in
    t.secrets <- (Unix.gettimeofday (), known);
    known

let kept t id events =
  match Chat.Store.record t.store events with
  | Error error -> Lwt.return_error (unwritable error)
  | Ok () -> (
      match Chat.Ledger.conversation (Chat.Store.ledger t.store) id with
      | Some { visibility = Shared; _ } ->
          let* secrets = secrets t in
          Lwt.return (Result.map_error unwritable (Result.map ignore (Chat.Store.publish t.store ~secrets id)))
      | Some { visibility = Private; _ } | None -> Lwt.return_ok ())

let recall t conversation = Result.to_option (Result.map Chat.Recall.prompt (found t conversation))

let resolved t context =
  match Assist.Context.parse context with
  | Error (`Context error) -> Lwt.return_error (Protocol.Context_refused { error = Assist.Context.json_of_error error })
  | Ok items ->
      Lwt.map
        (Result.map_error (fun (`Context error) -> Protocol.Context_refused { error = Assist.Context.json_of_error error }))
        (Assist.Context.resolve ~project:t.project ~hub:t.hub ~recall:(recall t) t.log items)

let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path
let chat_of t session : Projects.Places.chat = { project = Projects.Project.key t.this; session }

let described_project places project =
  let+ listed = Projects.Project.checkouts project in
  let agents = List.fold_left Filename.concat (real (Projects.Project.folder project)) [ ".teaide"; "worktrees"; "" ] in
  let checkouts =
    List.filter
      (fun (checkout : Projects.Checkout.t) -> not (String.starts_with ~prefix:agents (real checkout.path)))
      (Result.value ~default:[ Projects.Checkout.unversioned (Projects.Project.folder project) ] listed)
  in
  let protocol (checkout : Projects.Checkout.t) =
    Projects.Checkout.to_protocol checkout (Projects.Ownership.owner_to_protocol (Projects.Places.owner places (real checkout.path)))
  in
  ( checkouts,
    ({
       key = Projects.Project.key project;
       name = Projects.Project.name project;
       folder = Projects.Project.folder project;
       kind = Projects.Project.kind project;
       checkouts = List.map protocol checkouts;
     }
      : Protocol.chat_project) )

let placing t =
  let places = Projects.Places.read ~home:t.machine.data in
  let+ checkouts, project = described_project places t.this in
  let here = real t.project in
  let standing =
    Option.value ~default:(Projects.Checkout.unversioned here)
      (List.find_map Fun.id
         [
           List.find_opt (fun (checkout : Projects.Checkout.t) -> real checkout.path = here) checkouts;
           List.find_opt (fun (checkout : Projects.Checkout.t) -> checkout.kind = Main_folder) checkouts;
         ])
  in
  let place session =
    let chat = chat_of t session in
    let checkout = Projects.Places.runs_in places chat ~standing checkouts in
    ( ({
         project = project.key;
         name = project.name;
         kind = project.kind;
         checkout = Projects.Checkout.to_protocol checkout (Projects.Ownership.owner_to_protocol (Projects.Places.owner places (real checkout.path)));
       }
        : Protocol.chat_location),
      Projects.Places.filing places chat,
      checkout )
  in
  (project, place)

let where t session =
  let+ _, place = placing t in
  let _, _, checkout = place session in
  Agents.Checkout checkout

module Wire = struct
  type place = { worktree : string; branch : string option } [@@deriving to_json]
  type origin = { project : Chat.Ulid.t; worktree : string; branch : string option } [@@deriving to_json]
  type counted_place = { worktree : string; branch : string option; threads : int } [@@deriving to_json]
  type pin = Pinned [@name "pinned"] | Unpinned [@name "unpinned"] [@@deriving to_json] [@@compact_variants]
  type shelf = Active [@name "active"] | Archived [@name "archived"] [@@deriving to_json] [@@compact_variants]
  type visibility = Shared [@name "shared"] | Private [@name "private"] [@@deriving to_json] [@@compact_variants]

  type row = {
    id : Chat.Ulid.t;
    title : string;
    started : string;
    updated : string;
    authors : Chat.Author.t list;
    turns : int;
    preview : string;
    forked : bool;
    starter : Chat.Author.t;
    origin : origin option;
    linked : place list;
    pin : pin;
    shelf : shelf;
    visibility : visibility;
  }
  [@@deriving to_json]

  type listing = { threads : row list; total : int; places : counted_place list; query : string option } [@@deriving to_json]
  type pending = { question : string; steps : string list } [@@deriving to_json]
  type fork = { source : Chat.Ulid.t; through : Chat.Ulid.t; title : string option } [@@deriving to_json]

  type turn_kind =
    | Said [@name "said"]
    | Answered [@name "answered"]
    | Unanswered [@name "unanswered"]
    | Moved [@name "moved"]
    | Acted [@name "acted"]
  [@@deriving to_json] [@@compact_variants]

  type turn = {
    id : Chat.Ulid.t;
    author : Chat.Author.t;
    time : string;
    quoted : Chat.Ulid.t option;
    kind : turn_kind;
    text : string option; [@option] [@drop_default]
    context : Protocol.context_item list option; [@option] [@drop_default]
    steps : string list option; [@option] [@drop_default]
    reply_to : Chat.Ulid.t option; [@option] [@drop_default]
    sources : Protocol.citation list option; [@option] [@drop_default]
    tokens : int option; [@option] [@drop_default]
    fault : Protocol.question_fault option; [@option] [@drop_default]
    into : string option; [@option] [@drop_default]
    project_kind : Protocol.project_kind option; [@option] [@drop_default]
    by : Protocol.chat_mover option; [@option] [@drop_default]
    action : Protocol.chat_action option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type viewed = {
    id : Chat.Ulid.t;
    title : string;
    started : string;
    updated : string;
    authors : Chat.Author.t list;
    turns : turn list;
    pending : pending option;
    fork : fork option;
    file : string option;
    starter : Chat.Author.t;
    origin : origin option;
    linked : place list;
    pin : pin;
    shelf : shelf;
    visibility : visibility;
  }
  [@@deriving to_json]

  type cited = { id : string; title : string option; found : bool } [@@deriving to_json]
  type citations = { commit : string; threads : cited list } [@@deriving to_json]
  type exported = { id : Chat.Ulid.t; title : string; markdown : string } [@@deriving to_json]
  type chats = { chats : Protocol.chat_row list } [@@deriving to_json]
  type projects = { projects : Protocol.chat_project list; this : string; home : string } [@@deriving to_json]

  type conversation_context = { kind : string; conversation : string } [@@deriving to_json]
  type attachment_context = { kind : string; file : string; name : string; media : string; item : Protocol.waiting_item option [@option] } [@@deriving to_json]
  type open_folder = { folder : string } [@@deriving to_json]

  let origin (conversation : Chat.Conversation.t) =
    Option.map (fun (origin : Chat.Conversation.origin) -> { project = origin.project; worktree = origin.place.worktree; branch = origin.place.branch }) conversation.origin

  let linked (conversation : Chat.Conversation.t) =
    List.map (fun (place : Chat.Event.place) -> ({ worktree = place.worktree; branch = place.branch } : place)) conversation.linked

  let pin (conversation : Chat.Conversation.t) = match conversation.pin with Pinned -> Pinned | Unpinned -> Unpinned
  let shelf (conversation : Chat.Conversation.t) = match conversation.shelf with Active -> Active | Archived -> Archived
  let visibility (conversation : Chat.Conversation.t) = match conversation.visibility with Shared -> Shared | Private -> Private
end

let attached leading (attachments : Protocol.chat_attachment list) =
  `List
    (leading
    @ List.map
        (fun (attachment : Protocol.chat_attachment) ->
          (Wire.attachment_context_to_json { kind = "attachment"; file = attachment.file; name = attachment.name; media = attachment.media; item = attachment.item } :> Yojson.Safe.t))
        attachments)

let given t conversation ~context =
  Lwt.map
    (fun where -> { Grooming.where; context; recalled = Option.value ~default:"" (recall t conversation) })
    (where t (Thread_session { conversation }))

let rec posted t ~author ~context ?action ?told ~words destination text =
  let asked_with = context in
  let began destination =
    let id, recalled = match destination with Opening id -> (id, "") | Following conversation -> (conversation.id, Chat.Recall.prompt conversation) in
    match String.trim text with
    | "" -> Lwt.return_error Protocol.Turn_empty
    | text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
    | text -> (
        let* context = resolved t context in
        match context with
        | Error problem -> Lwt.return_error problem
        | Ok context -> (
            let conversation = Protocol.Conversation_id (Chat.Ulid.to_string id) in
            let said, saying =
              match words with
              | Saying ->
                  let said = event t ~author id (Turn { turn = Said { text; context = List.map Assist.Context.to_protocol context }; quoted = None }) in
                  (said.id, [ said ])
              | Said_before turn -> (turn, [])
            in
            let* where = match destination with Opening _ -> Lwt.return Agents.Core_folder | Following _ -> where t (Thread_session { conversation }) in
            let native = match destination with Opening _ -> Native_session.Opening | Following conversation -> conversation.native in
            match Agents.ask t.agents ~where ~thread:(Some { conversation; turn = Chat.Ulid.to_string said; native }) ~recalled ~context ?action
                    (Option.value ~default:text
                       (Option.fold ~none:(Option.map (fun known -> known ^ "\n\nThe person now says:\n" ^ text) (Grooming.pending t.grooming conversation)) ~some:Option.some told))
            with
            | Error problem -> Lwt.return_error problem
            | Ok (_, outcome) -> (
                let* kept_said = kept t id ((match destination with Opening _ -> placed t ~author id | Following _ -> []) @ saying) in
                match kept_said with
                | Error problem -> Lwt.return_error problem
                | Ok () ->
                    let answer =
                      let* outcome = outcome in
                      let turn : Chat.Event.turn =
                        match outcome with
                        | Ok (answered : Agents.answered) -> Answered { reply_to = said; text = answered.answer; sources = answered.sources; tokens = answered.tokens }
                        | Error fault -> Unanswered { reply_to = said; fault }
                      in
                      let model = match outcome with Ok answered -> answered.model | Error _ -> "Ask" in
                      let reply = event t ~author:(Chat.Author.assistant ~model) id (Turn { turn; quoted = None }) in
                      let bound =
                        Option.fold ~none:[]
                          ~some:(fun place -> [ event t ~author:(Chat.Author.assistant ~model) id (Bound (Answered_in { place; reply = reply.id })) ])
                          (Result.fold ~ok:(fun (answered : Agents.answered) -> answered.native) ~error:(fun _ -> None) outcome)
                      in
                      let* _ = kept t id (reply :: bound) in
                      let turn = Chat.Ulid.to_string said in
                      let+ () =
                        Option.fold ~none:Lwt.return_unit
                          ~some:(fun (({ wish; asked; _ } : Agents.grooming), owner) ->
                            Hashtbl.remove t.called turn;
                            match (outcome, Grooming.partner t.grooming (Thread_session { conversation }) wish.partner) with
                            | Error _, _ | _, Error _ -> Lwt.return_unit
                            | Ok _, Ok table -> (
                                let begin_ () = Lwt.map (fun given -> Grooming.begun t.grooming table given ~conversation ~turn asked) (given t conversation ~context) in
                                match (wish.called_for, Model.backing table.second.model) with
                                | Person, Key _ -> begin_ ()
                                | Person, Plan _ when String.equal (Chat.Author.key author) (Chat.Author.key owner) -> begin_ ()
                                | (Person | Agent), (Plan _ | Key _) -> Lwt.return (Grooming.offered t.grooming table ~conversation ~turn asked)))
                          (Hashtbl.find_opt t.called turn)
                      in
                      (match (Hashtbl.find_opt t.models turn, outcome, found t conversation) with
                      | Some ({ next = Some name; _ } as onward), Ok _, Ok current ->
                          Hashtbl.replace t.models turn { onward with next = None };
                          Lwt.async (fun () ->
                              let* begun =
                                posted t ~author ~context:asked_with
                                  ~told:("This chat is on " ^ name ^ " now, as the person asked: you are it. Go on with their request:\n\n" ^ text)
                                  ~words:(Said_before said) (Following current) text
                              in
                              Result.fold ~ok:(fun posted -> Lwt.map ignore posted.answer) ~error:(fun _ -> Lwt.return_unit) begun)
                      | (Some _ | None), (Ok _ | Error _), (Ok _ | Error _) -> Hashtbl.remove t.models turn);
                      outcome
                    in
                    Lwt.return_ok { conversation; turn = Chat.Ulid.to_string said; answer })))
  in
  match destination with
  | Opening _ -> Lwt.map (Result.map_error (fun problem -> Refused problem)) (began destination)
  | Following conversation ->
      let conversation = Protocol.Conversation_id (Chat.Ulid.to_string conversation.id) in
      if not (Hashtbl.mem t.turns conversation) then Hashtbl.replace t.turns conversation (Lwt_mutex.create ());
      Lwt_mutex.with_lock (Hashtbl.find t.turns conversation) (fun () ->
          match (found t conversation, List.exists (fun (_, turn) -> Option.map fst turn = Some conversation) (open_questions t)) with
          | Error problem, _ -> Lwt.return_error (Refused problem)
          | Ok _, true -> Lwt.return_error Under_way
          | Ok current, false -> Lwt.map (Result.map_error (fun problem -> Refused problem)) (began (Following current)))

let told_plainly begun =
  Lwt.map
    (Result.map_error (function
      | Refused problem -> problem
      | Under_way -> Protocol.Correction_refused { report = "This chat is still working. Send this once it is done." }))
    begun

let ask t ~author ~context text = told_plainly (posted t ~author ~context ~words:Saying (Opening (Chat.Ulid.fresh ~time:(now ()))) text)

let action t ~author (action : Protocol.provider_action) =
  let title = match action with Review_working_tree -> "Review uncommitted changes" in
  told_plainly (posted t ~author ~context:(attached [] []) ~action ~words:Saying (Opening (Chat.Ulid.fresh ~time:(now ()))) title)

let reply t ~author ~context conversation text =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found -> told_plainly (posted t ~author ~context ~words:Saying (Following found) text)

let groomed t ~author ~attachments conversation partner text =
  let session = Protocol.Thread_session { conversation } in
  match (found t conversation, Grooming.seated t.grooming session partner, Derived.Words.spoken (Some text)) with
  | Error problem, _, _ | _, Error problem, _ -> Lwt.return_error problem
  | Ok _, Ok _, None -> Lwt.return_error Protocol.Turn_empty
  | Ok _, Ok _, Some text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
  | Ok found, Ok table, Some text -> (
      let* context = resolved t (attached [] attachments) in
      match context with
      | Error problem -> Lwt.return_error problem
      | Ok context -> (
          let* given = given t conversation ~context in
          let said = event t ~author found.id (Turn { turn = Said { text; context = List.map Assist.Context.to_protocol context }; quoted = None }) in
          let* recorded = kept t found.id [ said ] in
          match recorded with
          | Error problem -> Lwt.return_error problem
          | Ok () ->
              Grooming.begun t.grooming table given ~conversation ~turn:(Chat.Ulid.to_string said.id) text;
              Lwt.return_ok ()))

let groom_answered t ~author conversation text =
  match (found t conversation, Option.map (fun (groom : Protocol.groom) -> groom.stage) (Grooming.latest t.grooming conversation), Derived.Words.spoken (Some text)) with
  | Ok found, Some (Groom_asking _), Some text ->
      Some
        (let* given = given t conversation ~context:[] in
         let said = event t ~author found.id (Turn { turn = Said { text; context = [] }; quoted = None }) in
         Option.fold ~none:(Lwt.return_error (Protocol.Correction_refused { report = "The models of this task are not set up any more." }))
           ~some:(fun () -> kept t found.id [ said ])
           (Grooming.answered t.grooming given conversation ~after:(Chat.Ulid.to_string said.id) text))
  | (Ok _ | Error _), (Some _ | None), (Some _ | None) -> None

let groom_partner t conversation groom = Result.map (fun (found : Protocol.groom) -> found.partner) (Grooming.found t.grooming conversation groom)

let groom_stepped t ~author conversation groom step =
  match (found t conversation, Grooming.found t.grooming conversation groom) with
  | Error problem, _ | _, Error problem -> Lwt.return_error problem
  | Ok found, Ok groom -> (
      let context =
        List.find_map
          (fun (turn : Chat.Conversation.turn) ->
            match turn.turn with Said { context; _ } when Chat.Ulid.to_string turn.id = groom.turn -> Some (Assist.Context.attachments context) | _ -> None)
          found.turns
      in
      let context = attached [] (Option.value ~default:[] context) in
      let* resolved = resolved t context in
      match resolved with
      | Error problem -> Lwt.return_error problem
      | Ok resolved -> (
          let* given = given t conversation ~context:resolved in
          match Grooming.stepped t.grooming given groom step with
          | Error problem -> Lwt.return_error problem
          | Ok Settled -> Lwt.return_ok None
          | Ok (Says { said; told; sent }) ->
              let written = match (step, groom.stage) with Groom_start, Groom_ready { task; _ } -> Some (Groom.told task) | _, _ -> None in
              let answer =
                Option.fold ~none:[]
                  ~some:(fun text ->
                    Option.fold ~none:[]
                      ~some:(fun reply_to ->
                        [ event t ~author:(Chat.Author.assistant ~model:groom.first.name) found.id (Turn { turn = Answered { reply_to; text; sources = []; tokens = 0 }; quoted = None }) ])
                      (Result.to_option (Chat.Ulid.of_string groom.turn)))
                  written
              in
              let* posted = told_plainly (posted t ~author ~context ~told ~words:Saying (Following found) said) in
              match posted with
              | Error problem -> Lwt.return_error problem
              | Ok posted ->
                  sent ();
                  Lwt.map (Result.map (fun () -> Some posted)) (kept t found.id answer)))

let groom_called t ~owner (grooming : Agents.grooming) =
  let session = Protocol.Thread_session { conversation = grooming.thread } in
  Result.bind (Grooming.partner t.grooming session grooming.wish.partner) (fun table ->
      match (grooming.wish.called_for, Grooming.latest t.grooming grooming.thread) with
      | Agent, Some _ -> Error "This chat was offered it before. Do not offer it again: go on with the request."
      | (Person | Agent), (Some _ | None) ->
          Hashtbl.replace t.called grooming.turn (grooming, owner);
          Ok
            (match grooming.wish.called_for with
            | Person -> Printf.sprintf "%s and you start on it when this turn ends. Change nothing: end the turn now with one short sentence that says so." table.second.name
            | Agent ->
                Printf.sprintf
                  "The person sees two buttons under your message, one to think it through with %s and one to start now. Change nothing: end the turn now with one or two plain sentences on what makes this reach further than it looks."
                  table.second.name))

let steer t ~author conversation text =
  Option.map
    (fun deliver ->
      match (found t conversation, String.trim text) with
      | Error problem, _ -> Lwt.return_error problem
      | Ok _, "" -> Lwt.return_error Protocol.Turn_empty
      | Ok _, text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
      | Ok found, text ->
          let said = event t ~author found.id (Turn { turn = Said { text; context = [] }; quoted = None }) in
          let* result = deliver text in
          match result with
          | Error report -> Lwt.return_error (Protocol.Correction_refused { report })
          | Ok () -> kept t found.id [ said ])
    (Agents.steer_question t.agents conversation)

let said t ~author conversation text =
  match (found t conversation, String.trim text) with
  | Error problem, _ -> Lwt.return_error problem
  | Ok _, "" -> Lwt.return_error Protocol.Turn_empty
  | Ok _, text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
  | Ok found, text -> kept t found.id [ event t ~author found.id (Turn { turn = Said { text; context = [] }; quoted = None }) ]

type room_place = { checkout : string; title : string }

let room_place t conversation =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found ->
      let+ _, place = placing t in
      let _, _, (checkout : Projects.Checkout.t) = place (Thread_session { conversation }) in
      Ok { checkout = checkout.path; title = found.title }

let spoken t (Protocol.Conversation_id key as conversation) =
  Result.fold ~error:(fun _ -> [])
    ~ok:(fun (found : Chat.Conversation.t) ->
      List.filter_map
        (fun (turn : Chat.Conversation.turn) ->
          let at = Duration.to_seconds (Duration.of_ms turn.stamp.time) in
          match (turn.turn, turn.author) with
          | Said { text; _ }, Person { name; _ } -> Some { Lanes.Catchup.at; chat = key; speaker = Person name; words = text }
          | Answered { text; _ }, _ -> Some { Lanes.Catchup.at; chat = key; speaker = Chat_agent; words = text }
          | Said _, Assistant _ | (Unanswered _ | Moved _ | Acted _), _ -> None)
        found.turns)
    (found t conversation)

let fork t ~author conversation ~turn =
  Result.bind (found t conversation) (fun source ->
      match Chat.Ulid.of_string turn with
      | Error (`Ulid _) -> Error (Protocol.Turn_not_found { conversation; turn })
      | Ok through -> (
          match
            Chat.Fork.events ~source ~through ~author (fun () -> (Chat.Ulid.fresh ~time:(now ()), Chat.Store.stamp t.store))
          with
          | Error (`Fork (Chat.Fork.No_such_turn _)) -> Error (Protocol.Turn_not_found { conversation; turn })
          | Ok (id, events) ->
              Result.map
                (fun () -> Protocol.Conversation_id (Chat.Ulid.to_string id))
                (Result.map_error unwritable (Chat.Store.record t.store (placed t ~author id @ events)))))

let time millis =
  let t = Unix.gmtime (Duration.to_seconds (Duration.of_ms millis)) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let listed t { query; listing; worktree; branch; limit } =
  let ledger = Chat.Store.ledger t.store in
  let all = List.filter (fun (c : Chat.Conversation.t) -> c.fate = Live) (Chat.Ledger.conversations ledger) in
  let index =
    match t.index with
    | Some (version, index) when version = Chat.Store.version t.store -> index
    | Some _ | None ->
        let index = Chat.Index.build all in
        t.index <- Some (Chat.Store.version t.store, index);
        index
  in
  let matching =
    Option.fold ~none:all
      ~some:(fun query ->
        match String.trim query with
        | "" -> all
        | query -> List.filter_map (fun id -> List.find_opt (fun (c : Chat.Conversation.t) -> Chat.Ulid.compare c.id id = 0) all) (Chat.Index.search index query))
      query
  in
  let shown =
    match listing with
    | Current ->
        let current = List.filter (fun (c : Chat.Conversation.t) -> c.shelf = Active) matching in
        List.filter (fun (c : Chat.Conversation.t) -> c.pin = Pinned) current @ List.filter (fun (c : Chat.Conversation.t) -> c.pin = Unpinned) current
    | Pinned -> List.filter (fun (c : Chat.Conversation.t) -> c.pin = Pinned) matching
    | Archived -> List.filter (fun (c : Chat.Conversation.t) -> c.shelf = Archived) matching
    | Shared -> List.filter (fun (c : Chat.Conversation.t) -> c.visibility = Shared) matching
    | All -> matching
  in
  let places (c : Chat.Conversation.t) =
    Option.fold ~none:[] ~some:(fun (origin : Chat.Conversation.origin) -> [ origin.place ]) c.origin @ c.linked
  in
  let shown =
    List.filter
      (fun c ->
        List.exists
          (fun (place : Chat.Event.place) ->
            Option.fold ~none:true ~some:(fun wanted -> wanted = place.worktree) worktree
            && Option.fold ~none:true ~some:(fun wanted -> Some wanted = place.branch) branch)
          (places c)
        || (worktree, branch) = (None, None))
      shown
  in
  let row (c : Chat.Conversation.t) : Wire.row =
    let text (turn : Chat.Conversation.turn) = match turn.turn with Said { text; _ } | Answered { text; _ } -> text | Unanswered _ | Moved _ | Acted _ -> "" in
    {
      id = c.id;
      title = c.title;
      started = time c.started.time;
      updated = time c.updated.time;
      authors = c.authors;
      turns = List.length c.turns;
      preview = Option.fold ~none:"" ~some:(fun turn -> fst (Assist.Clip.cut ~room:140 (String.trim (text turn)))) (List.nth_opt (List.rev c.turns) 0);
      forked = Option.is_some c.fork;
      starter = c.starter;
      origin = Wire.origin c;
      linked = Wire.linked c;
      pin = Wire.pin c;
      shelf = Wire.shelf c;
      visibility = Wire.visibility c;
    }
  in
  let places =
    List.fold_left
      (fun counted place ->
        match List.assoc_opt place counted with
        | Some count -> (place, count + 1) :: List.remove_assoc place counted
        | None -> counted @ [ (place, 1) ])
      [] (List.concat_map places all)
    |> List.map (fun ((place : Chat.Event.place), count) -> { Wire.worktree = place.worktree; branch = place.branch; threads = count })
  in
  (Wire.listing_to_json { threads = List.map row (List.filteri (fun at _ -> at < max 1 limit) shown); total = List.length shown; places; query }
   :> Yojson.Safe.t)

let shown t conversation =
  Result.map
    (fun (c : Chat.Conversation.t) ->
      let events = Log.since t.log 0 in
      let pending =
        List.find_map
          (fun (asked : Protocol.event) ->
            match asked.body with
            | Question_asked { question = Question_id key as question; conversation = Some within; _ } when within = conversation ->
                let later = List.filter (fun (event : Protocol.event) -> event.seq > asked.seq) events in
                let settled =
                  List.exists
                    (fun (event : Protocol.event) ->
                      match event.body with
                      | Question_answered { question = settled; _ } | Question_failed { question = settled; _ } -> settled = question
                      | _ -> false)
                    later
                in
                if settled then None
                else
                  let steps =
                    List.filter_map
                      (fun (event : Protocol.event) ->
                        match event.body with Question_step { question = stepped; description; _ } when stepped = question -> Some description | _ -> None)
                      later
                  in
                  Some { Wire.question = key; steps }
            | _ -> None)
          (List.rev events)
      in
      let steps (turn : Chat.Conversation.turn) =
        List.find_map
          (fun (asked : Protocol.event) ->
            match asked.body with
            | Question_asked { question; turn = Some key; _ } when key = Chat.Ulid.to_string turn.id ->
                Some
                  (List.filter_map
                     (fun (event : Protocol.event) ->
                       match event.body with Question_step { question = stepped; description; _ } when stepped = question -> Some description | _ -> None)
                     events)
            | _ -> None)
          events
      in
      let turn (turn : Chat.Conversation.turn) =
        let plain kind : Wire.turn =
          {
            id = turn.id; author = turn.author; time = time turn.stamp.time; quoted = turn.quoted; kind;
            text = None; context = None; steps = None; reply_to = None; sources = None; tokens = None;
            fault = None; into = None; project_kind = None; by = None; action = None;
          }
        in
        match turn.turn with
        | Said { text; context } -> { (plain Wire.Said) with text = Some text; context = Some context; steps = Some (Option.value ~default:[] (steps turn)) }
        | Answered { reply_to; text; sources; tokens } ->
            { (plain Wire.Answered) with text = Some text; reply_to = Some reply_to; sources = Some sources; tokens = Some tokens }
        | Unanswered { reply_to; fault } -> { (plain Wire.Unanswered) with reply_to = Some reply_to; fault = Some fault }
        | Moved { into; kind; by } -> { (plain Wire.Moved) with into = Some into; project_kind = Some kind; by = Some by }
        | Acted action -> { (plain Wire.Acted) with action = Some action }
      in
      let fork =
        Option.map
          (fun (fork : Chat.Conversation.fork) ->
            let title = Option.map (fun (source : Chat.Conversation.t) -> source.title) (Chat.Ledger.conversation (Chat.Store.ledger t.store) fork.source) in
            { Wire.source = fork.source; through = fork.through; title })
          c.fork
      in
      let file =
        match c.visibility with
        | Shared -> Some (Filename.concat (Filename.concat ".teaide" "threads") (Chat.Ulid.to_string c.id ^ ".jsonl"))
        | Private -> None
      in
      (Wire.viewed_to_json
         {
           id = c.id; title = c.title; started = time c.started.time; updated = time c.updated.time;
           authors = c.authors; turns = List.map turn c.turns; pending; fork; file; starter = c.starter;
           origin = Wire.origin c; linked = Wire.linked c; pin = Wire.pin c; shelf = Wire.shelf c; visibility = Wire.visibility c;
         }
       :> Yojson.Safe.t))
    (found t conversation)

let cited t ~commit =
  let wanted = String.trim commit in
  let safe = wanted <> "" && String.for_all (fun c -> (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || String.contains "~^._/-" c) wanted && wanted.[0] <> '-' in
  let+ message =
    if safe then
      Lwt.catch
        (fun () ->
          Lwt.map
            (function Ok { Git_program.status = Unix.WEXITED 0; out; _ } -> out | Ok _ | Error (`Git_program _) -> "")
            (Git_program.run [ "-C"; t.home; "log"; "-1"; "--format=%B"; wanted; "--" ]))
        (fun _ -> Lwt.return "")
    else Lwt.return ""
  in
  let prefix = "TeaIDE-Thread:" in
  let named =
    List.filter_map
      (fun line ->
        let line = String.trim line in
        if String.starts_with ~prefix line then Some (String.trim (String.sub line (String.length prefix) (String.length line - String.length prefix))) else None)
      (String.split_on_char '\n' message)
  in
  let threads =
    List.map
      (fun id ->
        Result.fold
          ~ok:(fun (c : Chat.Conversation.t) -> { Wire.id; title = Some c.title; found = true })
          ~error:(fun _ -> { Wire.id; title = None; found = false })
          (found t (Protocol.Conversation_id id)))
      named
  in
  (Wire.citations_to_json { commit = wanted; threads } :> Yojson.Safe.t)

let exported t conversation =
  Result.map
    (fun (c : Chat.Conversation.t) -> (Wire.exported_to_json { id = c.id; title = c.title; markdown = Chat.Transcript.markdown c } :> Yojson.Safe.t))
    (found t conversation)

let recorded t seen =
  let+ () = Chat.Store.grown t.store seen in
  let fresh = Chat.Store.since t.store seen in
  ( seen + List.length fresh,
    List.map
      (fun (event : Chat.Event.t) ->
        Protocol.Conversation_recorded { conversation = Conversation_id (Chat.Ulid.to_string event.conversation); event = Chat.Event.to_json event })
      (List.filter (fun event -> Chat.Event.reach event = Published) fresh) )

let grown t = Chat.Store.grown t.store (Chat.Store.version t.store)

let chats t =
  Chats.of_events (Log.since t.log 0)
    (Chat.Ledger.conversations (Chat.Store.ledger t.store))

let answering t session ~answered =
  match Model.turn_selection ~project:t.project session with
  | Some (`Chat chosen) -> Some (Model.chosen chosen)
  | Some (`Project fallback) -> Some (Option.value ~default:(Model.chosen fallback) answered)
  | None -> (match answered with Some _ -> answered | None -> Result.to_option (Result.map Model.chosen (Model.read ~project:t.project)))

let folders t =
  t.project
  :: List.filter
       (fun folder -> folder <> t.project)
       (List.sort_uniq String.compare
          (t.machine.general :: t.machine.registered ()
          @ List.map (fun ((project : Protocol.chat_project), _) -> project.folder) (Projects.Listing.read ~home:t.machine.data)))

(** Who started a conversation, to the person who looks at it. *)
type starter = Viewer | Someone of string

let starter t ~(role : Protocol.role) ~viewer (c : Chat.Conversation.t) =
  let at checkout =
    let key = Chat.Author.key viewer and here = String.length (Chat.Ulid.to_string t.identity.checkout) in
    Chat.Ulid.to_string checkout ^ String.sub key here (String.length key - here)
  in
  let elsewhere = match role with Owner -> Seq.filter_map (fun folder -> Chat.Home.checkout ~home:folder) (List.to_seq (folders t)) | Guest -> Seq.empty in
  Option.fold
    ~none:(Someone (match c.starter with Person { name; _ } -> name | Assistant { model } -> model))
    ~some:(fun _ -> Viewer)
    (Seq.find (fun checkout -> at checkout = Chat.Author.key c.starter) (Seq.cons t.identity.checkout elsewhere))

let own_rows t ~viewer =
  let+ project, place = placing t in
  let origin : Protocol.session_ref -> Protocol.chat_origin = function
    | Goal_session _ -> Your_chat
    | Thread_session { conversation } ->
        Result.fold
          ~error:(fun _ -> Protocol.Your_chat)
          ~ok:(fun (c : Chat.Conversation.t) : Protocol.chat_origin ->
            match (starter t ~role:Owner ~viewer c, c.visibility) with
            | Someone starter, (Private | Shared) -> Their_chat { starter }
            | Viewer, Shared -> Your_shared_chat
            | Viewer, Private -> Your_chat)
          (found t conversation)
  in
  ( project,
    List.map
      (fun (row : Protocol.chat_row) ->
        let where, filing, _ = place row.session in
        { row with place = Some where; filing; last_model = answering t row.session ~answered:row.last_model; origin = Some (origin row.session) })
      (Projects.Window.present (Projects.Places.read ~home:t.machine.data) project (Chats.rows (chats t))) )

let chat_rows t ~viewer =
  let+ project, own = own_rows t ~viewer in
  let rows = List.filter (fun (row : Protocol.chat_row) -> match row.filing with Some (Filing_left _) -> false | Some _ | None -> true) own in
  Result.iter_error
    (fun (`Listing (Projects.Listing.Unwritable { path; report })) -> prerr_endline ("teaide: the chat list for other windows is not written, " ^ path ^ ": " ^ report))
    (Projects.Listing.write ~home:t.machine.data project rows);
  (Wire.chats_to_json { chats = rows } :> Yojson.Safe.t)

let destination t conversation = Chats.destination (chats t) conversation

let mark t session =
  answering t session ~answered:(Option.bind (List.find_opt (fun (row : Protocol.chat_row) -> row.session = session) (Chats.rows (chats t))) (fun row -> row.last_model))

let standing t session =
  match Projects.Places.presence (Projects.Places.read ~home:t.machine.data) (chat_of t session) with
  | Present -> Chats.shown (chats t) session
  | Gone -> None

let chat_state t session = Option.map (fun (thread : Protocol.chat_thread) -> thread.state) (standing t session)

let thread_of t (session : Protocol.session_ref) =
  Option.to_result
    ~none:
      (match session with
      | Goal_session { goal } -> Protocol.Goal_not_found { goal }
      | Thread_session { conversation } -> Protocol.Conversation_not_found { conversation })
    (standing t session)

let changed t (thread : Protocol.chat_thread) =
  let events = Log.since t.log 0 in
  List.concat_map
    (function
      | Protocol.Chat_edited { diff } -> Option.fold ~none:[] ~some:(Staging.Verdicts.changes diff) (Staging.Verdicts.of_events diff events)
      | _ -> [])
    thread.entries

let chat t (session : Protocol.session_ref) =
  let+ _, place = placing t in
  Result.map
    (fun (thread : Protocol.chat_thread) ->
      let where, filing, _ = place session in
      (Protocol.chat_thread_to_json { thread with place = Some where; filing } :> Yojson.Safe.t))
    (thread_of t session)

let changes t (session : Protocol.session_ref) =
  let* _, place = placing t in
  let* uncommitted =
    let _, _, (checkout : Projects.Checkout.t) = place session in
    Result.fold ~error:(fun _ -> Lwt.return [])
      ~ok:(fun thread ->
        Result.fold ~error:(fun (`Chat_files (Chat_files.Gone _)) -> Lwt.return []) ~ok:Chat_files.uncommitted (Chat_files.opened checkout.path (changed t thread)))
      (thread_of t session)
  in
  let+ pull =
    Option.fold ~none:Lwt.return_none
      ~some:(fun ({ pull; remarks; answer; words; standing } : Pull_review.t) ->
        let key = (pull.from, pull.commit) in
        let read =
          Option.value (Hashtbl.find_opt t.pulls key)
            ~default:
              (let read = Chat_files.between (Projects.Project.folder t.this) ~from:pull.from ~until:pull.commit in
               Hashtbl.replace t.pulls key read;
               read)
        in
        Lwt.map (fun (files, more) -> Some ({ pull; files; more; remarks; answer; words; standing } : Protocol.pull_review)) read)
      (Pull_review.of_events session (Log.since t.log 0))
  in
  Result.map
    (fun thread ->
      let review =
        Sessions.Oversight.review
          (Sessions.Settings.defaults ~project:t.project ~person:t.machine.config).edits
          (Sessions.Oversight.of_events session (Log.since t.log 0))
          (Sessions.Oversight.person ~config:t.machine.config)
      in
      (Protocol.chat_changes_to_json { session; files = changed t thread @ uncommitted; review; pull } :> Yojson.Safe.t))
    (thread_of t session)

let review_of t session = Option.to_result ~none:Protocol.Review_missing (Pull_review.of_events session (Log.since t.log 0))
let commits (pull : Protocol.pulled) : Projects.Pull_checkout.commits = { from = pull.from; commit = pull.commit }

let misplaced path line = Protocol.Remark_misplaced { path; line = (match (line : Protocol.pull_line) with Old_line { line } | New_line { line } -> line) }

let remarked t session remark ~path ~line text =
  let settled =
    Result.bind (review_of t session) (fun (review : Pull_review.t) ->
        Result.bind (Option.to_result ~none:Protocol.Remark_empty (Derived.Words.spoken (Some text))) (fun text ->
            match List.find_opt (fun (known : Protocol.pull_remark) -> Some known.remark = remark) review.remarks with
            | Some { standing = Remark_sent; _ } -> Error Protocol.Remark_settled
            | Some { standing = Remark_unsent; _ } | None -> Ok (review, text)))
  in
  match settled with
  | Error problem -> Lwt.return_error problem
  | Ok (review, text) ->
      let+ places = Projects.Pull_checkout.places t.this (commits review.pull) path in
      Option.fold
        ~none:(Error (misplaced path line))
        ~some:(fun _ ->
          let remark = Option.value ~default:(Protocol.Remark_id (Printf.sprintf "r%d" (Log.last t.log + 1))) remark in
          ignore (Log.append t.log ~session:t.session (Pull_review_remarked { session; remark = { remark; by = Remark_by_person; path; line; text; standing = Remark_unsent } }));
          Ok ())
        (Pull_places.placed places line)

let unremarked t session remark =
  Result.bind (review_of t session) (fun review ->
      match List.exists (fun (known : Protocol.pull_remark) -> known.remark = remark) (Pull_review.unsent review) with
      | false -> Error Protocol.Remark_settled
      | true ->
          ignore (Log.append t.log ~session:t.session (Pull_review_dropped { session; remark }));
          Ok ())

let review_sent t session ~answer ~words =
  Lwt_mutex.with_lock t.sending (fun () ->
      match Result.bind (review_of t session) (fun review -> Result.map_error (fun `Nothing_said -> Protocol.Review_empty) (Pull_review.Outgoing.of_review review ~answer ~words)) with
      | Error problem -> Lwt.return_error problem
      | Ok outgoing ->
          let* misplaced =
            Lwt_list.filter_map_s
              (fun (remark : Protocol.pull_remark) ->
                let+ places = Projects.Pull_checkout.places t.this (commits (Pull_review.Outgoing.pull outgoing)) remark.path in
                match Pull_places.placed places remark.line with Some _ -> None | None -> Some (misplaced remark.path remark.line))
              (Pull_review.Outgoing.remarks outgoing)
          in
          Option.fold ~some:Lwt.return_error ~none:(
          Lwt.map
            (Result.fold
               ~error:(fun (`Github error) -> Error (Protocol.Review_unsent { report = Pull_github.explained error }))
               ~ok:(fun url ->
                 ignore
                   (Log.append t.log ~session:t.session
                      (Pull_review_sent
                         {
                           session;
                           answer;
                           words = Pull_review.Outgoing.words outgoing;
                           remarks = List.map (fun (remark : Protocol.pull_remark) -> remark.remark) (Pull_review.Outgoing.remarks outgoing);
                           url;
                         }));
                 Ok ()))
            (Pull_github.sent outgoing))
            (List.nth_opt misplaced 0))

let edits_chosen t (session : Protocol.session_ref) (choice : Protocol.edits_choice) =
  Result.bind (thread_of t session) (fun _ ->
      Result.map
        (fun () -> ignore (Log.append t.log ~session:t.session (Chat_edits_chosen { session; choice })))
        (match choice with
        | Edits_review_each | Edits_trust_chat -> Ok ()
        | Edits_trust_all ->
            Result.map_error
              (fun (`Oversight (Sessions.Oversight.Unwritable { path; report })) -> Protocol.Settings_unwritable { path; report })
              (Sessions.Oversight.trust_all ~config:t.machine.config)))

let checkout t (session : Protocol.session_ref) =
  let+ _, place = placing t in
  Result.bind (thread_of t session) (fun thread ->
      let _, _, (checkout : Projects.Checkout.t) = place session in
      Result.map_error (fun (`Chat_files (Chat_files.Gone path)) -> Protocol.Checkout_gone { path }) (Chat_files.opened checkout.path (changed t thread)))

let started t ~by ~attachments (Protocol.Conversation_id key as conversation) text =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok _ ->
      let* where = where t (Thread_session { conversation }) in
      Lwt.map
        (fun context -> Result.bind context (fun context -> Agents.start t.agents ~where ~context ~by:(Some by) text))
        (resolved t (attached [ (Wire.conversation_context_to_json { kind = "conversation"; conversation = key } :> Yojson.Safe.t) ] attachments))


let resumed t ~author conversation (held : Projects.Places.held) said =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun found -> told_plainly (posted t ~author ~context:(attached [] held.message.attachments) ~words:(Said_before said) (Following found) held.message.text))
    (found t conversation)

let stalled t conversation =
  match (chat_state t (Thread_session { conversation }), Option.map (fun (c : Chat.Conversation.t) -> List.rev c.turns) (Result.to_option (found t conversation))) with
  | ( Some (Chat_done | Chat_failed | Chat_idle),
      Some ({ turn = Unanswered { reply_to; fault = Ask_unreachable { fault = Usage_limit _ | Signed_out _ } }; _ } :: before) ) ->
      List.find_map
        (fun (turn : Chat.Conversation.turn) ->
          match turn.turn with
          | Said { text; context } when turn.id = reply_to ->
              Some { Projects.Places.message = { text; attachments = Assist.Context.attachments context }; said = Some (Chat.Ulid.to_string reply_to); groom_with = None }
          | Said _ | Answered _ | Unanswered _ | Moved _ | Acted _ -> None)
        before
  | _, _ -> None

let worked t ~by ({ thread; kind; asked } : Agents.working) =
  let fresh () = Lwt.map (Result.map ignore) (started t ~by ~attachments:asked.attachments thread asked.text) in
  let followed goal =
    let* context = resolved t (attached [] asked.attachments) in
    match Result.bind context (fun context -> Agents.send t.agents ~by:by.name ~author:(Some by) ~context ~to_:(Goal goal) ~mixed:Keep_here asked.text) with
    | Error problem -> Lwt.return_error problem
    | Ok (Elsewhere _) -> fresh ()
    | Ok (Started _ | Followed _ | Interjected _ | Changed _ | Asked _) -> Lwt.return_ok ()
  in
  match kind with
  | Projects.Lookup.New_work -> fresh ()
  | Same_work -> Option.fold ~none:fresh ~some:(fun goal () -> followed goal) (Chats.continued (chats t) thread) ()

let stopped t question =
  let asked = Agents.stop_question t.agents question in
  match
    Option.map (destination t)
      (List.find_map
         (fun (event : Protocol.event) ->
           match event.body with Question_asked { question = asked; conversation; _ } when asked = question -> conversation | _ -> None)
         (Log.since t.log 0))
  with
  | Some (Steer goal) -> Agents.stop_goal t.agents goal
  | Some Answer | None -> asked

let plainly : Protocol.problem -> string = function
  | Model_not_configured { setup = Helpers_need_key } -> Model.helpers_need_key
  | Model_not_configured _ -> "There is no model to do this with here yet. Choose one with the model chip, then ask again."
  | Chat_place_refused { report; _ } | Project_unopened { report; _ } -> report
  | Turn_empty -> "The message is empty."
  | Turn_too_long { length } -> Printf.sprintf "The message is too long: %d characters." length
  | _ -> "TeaIDE could not do that here. Tell the person in one sentence that it did not work, and ask how to go on."

let refused (refusal : Protocol.place_refusal) =
  let report =
    match refusal with
    | Unknown_checkout { path } -> path ^ " is not a checkout of this project."
    | Goal_stays -> "A goal works in its own project; move the chat it started from instead."
    | Not_filed_by_model -> "Only a chat TeaIDE filed out of General goes back with Keep it in General."
    | Bad_branch_name { name } -> "git does not take " ^ name ^ " as a branch name."
    | Place_git_failed { report } -> report
    | Persons_worktree -> "This worktree is yours; TeaIDE removes only the worktrees it made."
    | Work_open -> "The chat's work in this worktree is neither merged nor discarded."
    | Has_changes { files } -> Printf.sprintf "The worktree has %d uncommitted change%s." files (if files = 1 then "" else "s")
    | Unknown_folder { path } -> "There is no folder at " ^ path ^ "."
    | Places_unwritable { path; report } -> "TeaIDE could not write " ^ path ^ ": " ^ report
  in
  Protocol.Chat_place_refused { refusal; report }

let noted t entries =
  List.fold_left
    (fun written entry ->
      Result.bind written (fun () ->
          Result.map_error
            (fun (`Places (Projects.Places.Unwritable { path; report })) -> refused (Places_unwritable { path; report }))
            (Projects.Places.append ~home:t.machine.data entry)))
    (Ok ()) entries

let deleted t ~role ~author conversation =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found ->
      let session = Protocol.Thread_session { conversation } in
      let left author change =
        Lwt.map
          (fun kept -> Result.bind kept (fun () -> noted t [ Deleted { chat = chat_of t session } ]))
          (kept t found.id [ event t ~author found.id change ])
      in
      (match starter t ~role ~viewer:author found with
      | Viewer ->
          List.iter
            (function
              | Chats.Goal goal -> ignore (Agents.stop_goal t.agents goal)
              | Question question -> ignore (Agents.stop_question t.agents question))
            (Chats.working (chats t) session);
          Agents.close_room t.agents conversation;
          left found.starter Deleted
      | Someone _ -> left author Hidden)

let set t ~role ~author conversation setting =
  match found t conversation with
  | Error problem -> Lwt.return_error problem
  | Ok found -> (
      let changed change = kept t found.id [ event t ~author found.id change ] in
      match (setting : Protocol.conversation_setting) with
      | Set_title { title } -> (
          match String.trim title with
          | "" -> Lwt.return_error Protocol.Title_empty
          | title when String.length title > 200 -> Lwt.return_error (Protocol.Title_too_long { length = String.length title })
          | title -> changed (Titled title))
      | Set_pinned -> changed (Pin Pinned)
      | Set_unpinned -> changed (Pin Unpinned)
      | Set_archived -> changed (Shelf Archived)
      | Set_restored -> changed (Shelf Active)
      | Set_shared -> (
          let shared = event t ~author found.id (Visibility Shared) in
          let* secrets = secrets t in
          let refused =
            List.find_map
              (fun event ->
                match Chat.Redaction.published secrets event with
                | Ok _ -> None
                | Error (`Redaction (Chat.Redaction.Token_shaped shape)) -> Some shape
                | Error (`Redaction Chat.Redaction.Secret_remains) -> Some "known_secret")
              (List.filter (fun event -> Chat.Event.reach event = Published) (Chat.Ledger.of_conversation (Chat.Store.ledger t.store) found.id))
          in
          match refused with
          | Some shape -> Lwt.return_error (Protocol.Secret_left { conversation; shape })
          | None ->
              let* () = Worktree.excluded ~project:t.home in
              kept t found.id [ shared ])
      | Set_private ->
          Lwt.return
            (Result.bind
               (Result.map_error unwritable (Chat.Store.record t.store [ event t ~author found.id (Visibility Private) ]))
               (fun () -> Result.map_error unwritable (Chat.Store.withdraw t.store found.id)))
      | Set_deleted -> deleted t ~role ~author conversation)

let command t ~role ~author (command : Protocol.command) =
  match command with
  | Conversation_ask { question; context } ->
      Lwt.map
        (Result.map (fun (posted : posted) ->
             Lwt.async (fun () -> Lwt.map ignore posted.answer);
             Some (Protocol.Conversation_started { conversation = posted.conversation; turn = posted.turn })))
        (ask t ~author ~context question)
  | Conversation_reply { conversation; text; context } ->
      Lwt.map
        (Result.map (fun (posted : posted) ->
             Lwt.async (fun () -> Lwt.map ignore posted.answer);
             None))
        (reply t ~author ~context conversation text)
  | Conversation_fork { conversation; turn } ->
      Lwt.return (Result.map (fun conversation -> Some (Protocol.Conversation_started { conversation; turn })) (fork t ~author conversation ~turn))
  | Conversation_set { conversation; setting } -> Lwt.map (Result.map (fun () -> None)) (set t ~role ~author conversation setting)
  | other ->
      Lwt.return_error
        (Protocol.Wrong_channel { kind = Protocol.command_kind other })

let adopting t folder =
  Result.iter_error (fun report -> prerr_endline ("teaide: " ^ folder ^ " has no model of its own and did not take this one's: " ^ report)) (Model.adopted ~from:t.project ~into:folder)

let readied t key =
  Lwt.return
    (Result.iter
       (fun general -> if Projects.Project.key general = key then adopting t t.machine.general)
       (Projects.Project.of_folder ~general:t.machine.general t.machine.general))

let started_core t ~name folder =
  adopting t folder;
  let unopened cause report = { named = name; cause; report } in
  let classified error =
    let detail = match error with `Client (Integration.Client.Tool_failed { error; _ }) -> Some error | _ -> None in
    let fault = Option.bind detail Node.Fault.read in
    let report = Option.value (Option.bind fault (fun (fault : Node.Fault.t) -> fault.report)) ~default:(Integration.Hub.said error) in
    match Option.bind fault (fun (fault : Node.Fault.t) -> Derived.Word.read Node.Fault.Code.of_json fault.code) with
    | Some Core_late -> unopened Protocol.Core_late report
    | Some Core_failed -> unopened Protocol.Core_stopped report
    | Some (Daemon_unreachable | No_daemon) -> unopened Protocol.Daemon_silent report
    | Some Unknown_project -> unopened Protocol.Project_unknown report
    | Some _ | None -> unopened Protocol.Open_failed report
  in
  let placed opening =
    match Projects.Project.of_folder ~general:t.machine.general folder with
    | Ok (General { path }) ->
        Integration.Hub.guarded
          { ground = { home = Option.value ~default:Filename.dir_sep (Sys.getenv_opt "HOME"); projects = [ path ] }; ask = (fun _ -> Lwt.return Integration.Touch.Allowed) }
          opening
    | Ok _ | Error _ -> opening ()
  in
  let+ opened = Lwt.catch
    (fun () -> Lwt.map (Result.map_error classified) (placed (fun () -> Integration.Hub.call t.hub ~integration:"node" ~tool:"open" (Wire.open_folder_to_json { folder } :> Yojson.Safe.t))))
    (fun exn -> Lwt.return_error (unopened Protocol.Open_failed (Printexc.to_string exn)))
  in
  Result.bind opened (fun answer ->
      Option.to_result
        ~none:(unopened Protocol.Address_unsaid (Yojson.Safe.pretty_to_string answer))
        (Option.map (fun core -> Projects.Core.There core) (Projects.Core.of_daemon answer)))

let unanswered t ~(starter : Chat.Author.t) id (held : Projects.Places.held) fault =
  let failed reply_to = event t ~author:(Chat.Author.assistant ~model:"TeaIDE") id (Turn { turn = Unanswered { reply_to; fault }; quoted = None }) in
  Option.fold
    ~none:
      (let said = event t ~author:starter id (Turn { turn = Said { text = held.message.text; context = [] }; quoted = None }) in
       [ said; failed said.id ])
    ~some:(fun said -> [ failed said ])
    (Option.bind held.said (fun said -> Result.to_option (Chat.Ulid.of_string said)))

let unstarted t (session : Protocol.session_ref) message report =
  match session with
  | Goal_session _ -> Lwt.return_unit
  | Thread_session { conversation } ->
      Result.fold ~error:(fun _ -> Lwt.return_unit)
        ~ok:(fun (c : Chat.Conversation.t) -> Lwt.map ignore (kept t c.id (unanswered t ~starter:c.starter c.id message (Ask_not_started { report }))))
        (found t conversation)

let moved t (session : Protocol.session_ref) ~into ~arrival =
  match session with
  | Goal_session _ -> Lwt.return_error (refused Goal_stays)
  | Thread_session { conversation } -> (
      match (found t conversation, Projects.Project.of_folder ~general:t.machine.general into) with
      | Error problem, _ -> Lwt.return_error problem
      | Ok _, Error (`Project path) -> Lwt.return_error (refused (Unknown_folder { path }))
      | Ok _, Ok destination when Projects.Project.key destination = Projects.Project.key t.this -> Lwt.return_ok ()
      | Ok c, Ok destination -> (
          let* listed = Projects.Project.checkouts destination in
          let here = chat_of t session in
          let there : Projects.Places.chat = { project = Projects.Project.key destination; session } in
          let places = Projects.Places.read ~home:t.machine.data in
          let ledger = Chat.Ledger.of_conversation (Chat.Store.ledger t.store) c.id in
          let message, taken =
            match arrival with
            | Brought { handed = Some handed; _ } -> (Some handed.message, handed.taken)
            | Born | Brought { handed = None; _ } ->
                let held = Projects.Places.held places here in
                ( Option.map (fun (held : Projects.Places.held) -> held.message) held,
                  Option.bind held (fun (held : Projects.Places.held) -> Option.bind held.said (fun said -> Result.to_option (Chat.Ulid.of_string said))) )
          in
          let taken =
            Option.fold
              ~none:
                (Option.bind message (fun (message : Projects.Places.message) ->
                     List.find_map
                       (fun (sent : Chat.Event.t) -> match sent.change with Turn { turn = Said { text; _ }; _ } when text = message.text -> Some sent.id | _ -> None)
                       (List.rev ledger)))
              ~some:Option.some taken
          in
          let groom_with =
            match arrival with
            | Brought { handed = Some _; _ } -> None
            | Born | Brought { handed = None; _ } -> Option.bind (Projects.Places.held places here) (fun (held : Projects.Places.held) -> held.groom_with)
          in
          let held = Option.map (fun message : Projects.Places.held -> { message; said = Option.map Chat.Ulid.to_string taken; groom_with }) message in
          let arrived : Protocol.chat_filing =
            match arrival with
            | Born -> Filing_kept
            | Brought { by; _ } -> Filing_arrived { from = Projects.Project.key t.this; from_kind = Projects.Project.kind t.this; by }
          in
          let told =
            match arrival with
            | Born -> []
            | Brought { by; _ } ->
                let assistant = Chat.Author.assistant ~model:"TeaIDE" in
                let turned author turn = event t ~author c.id (Turn { turn; quoted = None }) in
                let tell start told =
                  List.fold_left
                    (fun (asked, lines) (told : Chats.told) ->
                      match told with
                      | Told_words text ->
                          let said = turned c.starter (Said { text; context = [] }) in
                          (said.Chat.Event.id, said :: lines)
                      | Told_said said -> (said, lines)
                      | Told_acted action -> (asked, turned assistant (Acted action) :: lines)
                      | Told_answer text -> (asked, turned assistant (Answered { reply_to = asked; text; sources = []; tokens = 0 }) :: lines))
                    start told
                in
                let before, closing =
                  List.fold_left
                    (fun (before, closing) (told : Chats.told) ->
                      match (before, told) with
                      | [], Told_answer _ -> ([], told :: closing)
                      | _, (Told_words _ | Told_said _ | Told_acted _ | Told_answer _) -> (told :: before, closing))
                    ([], [])
                    (List.rev (Chats.told (chats t) conversation))
                in
                let asked, lines = tell (c.id, []) before in
                let moved = event t ~author:c.starter c.id (Turn { turn = Moved { into = Projects.Project.name destination; kind = Projects.Project.kind destination; by }; quoted = None }) in
                List.rev (snd (tell (asked, moved :: lines) closing))
          in
          let carried =
            List.fold_left
              (fun carried (attachment : Protocol.chat_attachment) ->
                Result.bind carried (fun () ->
                    Result.map_error
                      (fun (`Attachment error) -> Protocol.Attachment_refused { name = attachment.name; report = Attachments.explained error })
                      (Attachments.carried ~from:(Attachments.folder ~project:t.project) ~into:(Attachments.folder ~project:(Projects.Project.folder destination)) attachment)))
              (Ok ())
              (Option.fold ~none:[] ~some:(fun (message : Projects.Places.message) -> message.attachments) message)
          in
          let carried =
            Result.bind carried (fun () ->
                Result.map_error
                  (fun report -> refused (Places_unwritable { path = Projects.Project.folder destination; report }))
                  (Model.carry ~from:t.project ~into:(Projects.Project.folder destination) session))
          in
          let home = Chat.Home.resolve (Projects.Project.folder destination) in
          let delivered =
            Result.bind carried (fun () ->
                Result.map_error unwritable
                  (Chat.Store.deliver ~home
                     (List.filter
                        (fun (sent : Chat.Event.t) ->
                          match (taken, sent.change) with
                          | Some taken, Turn { turn = Answered { reply_to; _ } | Unanswered { reply_to; _ }; _ } -> reply_to <> taken
                          | Some _, _ | None, _ -> true)
                        ledger
                     @ told)))
          in
          let abandoned (held : Projects.Places.held) fault =
            Result.iter_error
              (fun _ -> prerr_endline ("teaide: " ^ Projects.Project.name destination ^ " is not told that this chat's message did not start"))
              (Result.bind (noted t [ Released { chat = there } ]) (fun () ->
                   Result.map_error unwritable (Chat.Store.deliver ~home (unanswered t ~starter:c.starter c.id held fault))))
          in
          let waited opening () =
            let* started = opening in
            (match Hashtbl.find_opt t.opening there.project with
            | Some current when current == opening -> Hashtbl.remove t.opening there.project
            | _ -> ());
            let patience = Duration.of_seconds 60. and pause = Duration.of_seconds 1. in
            let folder = Projects.Project.folder destination in
            let foreign =
              match Node.Lock.current ~project:folder with
              | Live { home = Some home; _ } when real home = real t.machine.data -> None
              | Live holder -> Some holder
              | Stale -> None
            in
            let rec released foreign waited =
              match (Projects.Places.held (Projects.Places.read ~home:t.machine.data) there, started, foreign) with
              | None, _, _ -> Lwt.return_unit
              | Some message, Error { named; cause; report }, _ -> Lwt.return (abandoned message (Ask_not_opened { project = named; cause; report }))
              | Some message, Ok _, Some (holder : Node.Lock.holder) -> (
                  match Node.Takeover.of_process ~pid:holder.pid Core with
                  | Some other ->
                      let* () = Node.Takeover.stopped ~project:folder other in
                      released None Duration.zero
                  | None ->
                      Lwt.return
                        (abandoned message
                           (Ask_not_started
                              {
                                report =
                                  Printf.sprintf "%s is open in another TeaIDE (process %d) that is not yours to close. Close it, then send this again."
                                    (Projects.Project.name destination) holder.pid;
                              })))
              | Some message, Ok _, None when Duration.compare waited patience >= 0 ->
                  Lwt.return
                    (abandoned message
                       (Ask_not_started { report = Projects.Project.name destination ^ " did not start this message within " ^ Duration.said patience ^ ". Send it again." }))
              | Some _, Ok _, None -> Lwt.bind (Duration.sleep pause) (fun () -> released None (Duration.add waited pause))
            in
            released foreign Duration.zero
          in
          Lwt.return
            (Result.map
               (fun () ->
                 let opening =
                   match Hashtbl.find_opt t.opening there.project with
                   | Some pending -> pending
                   | None ->
                       let pending = started_core t ~name:(Projects.Project.name destination) (Projects.Project.folder destination) in
                       Hashtbl.add t.opening there.project pending;
                       pending
                 in
                 ignore (Log.append t.log ~session:t.session (Chat_moved { session; into = Projects.Project.folder destination; by = (match arrival with Born -> Moved_by_person | Brought { by; _ } -> by) }));
                 Lwt.async (waited opening))
               (Result.bind delivered (fun () ->
                    let behind =
                      List.filter
                        (fun (item : Chats.Delivery.message) -> item.chat = session && item.phase = Pending)
                        (Chats.Delivery.of_events (Log.since t.log 0))
                    in
                    Result.map
                      (fun () ->
                        List.iter
                          (fun (item : Chats.Delivery.message) ->
                            ignore (Log.append t.log ~session:t.session (Chat_queue_finished { number = item.number; failure = None; withdrawn = None })))
                          behind)
                      (noted t
                         (List.filter_map
                            (fun (checkout : Projects.Checkout.t) ->
                              match checkout.kind with
                              | Worktree -> Some (Projects.Places.Checked_out { chat = there; path = real checkout.path })
                              | Main_folder -> None)
                            (Option.to_list (Projects.Checkout.holding into (Result.value ~default:[] listed)))
                         @ Projects.Places.moved places here ~into:(Projects.Project.key destination) arrived held
                            (List.map
                               (fun (item : Chats.Delivery.message) : Projects.Places.queued -> { by = item.by; message = { text = item.text; attachments = item.attachments } })
                               behind))))))))

let begun t ~author ~attachments ~groom_with (place : Protocol.new_chat_place) text =
  let where = Projects.Placement.of_new ~general:t.machine.general ~this:t.this place in
  let ready =
    Result.map_error
      (fun (`Model setup) -> Protocol.Model_not_configured { setup })
      (Result.map ignore
         (match where with
         | Here -> Model.read ~project:t.project
         | There folder -> Result.fold ~ok:Result.ok ~error:(fun _ -> Model.read ~project:t.project) (Model.read ~project:folder)))
  in
  match (ready, String.trim text) with
  | Error problem, _ -> Lwt.return_error problem
  | Ok (), "" -> Lwt.return_error Protocol.Turn_empty
  | Ok (), text when String.length text > 16_384 -> Lwt.return_error (Protocol.Turn_too_long { length = String.length text })
  | Ok (), text -> (
      let id = Chat.Ulid.fresh ~time:(now ()) in
      let conversation = Protocol.Conversation_id (Chat.Ulid.to_string id) in
      let session = Protocol.Thread_session { conversation } in
      let title = String.trim (fst (Assist.Clip.cut ~room:80 (List.hd (String.split_on_char '\n' text)))) in
      match
        Result.bind
          (Result.map_error unwritable (Chat.Store.record t.store (placed t ~author id @ [ event t ~author id (Titled title) ])))
          (fun () -> noted t [ Held { chat = chat_of t session; text; attachments; said = None; groom_with }; Filed { chat = chat_of t session; filing = Filing_kept } ])
      with
      | Error problem -> Lwt.return_error problem
      | Ok () -> (
          match where with
          | Here -> Lwt.return_ok (conversation, where)
          | There into -> Lwt.map (Result.map (fun () -> (conversation, where))) (moved t session ~into ~arrival:Born)))

let release t send =
  let ledger = Chat.Store.ledger t.store in
  let ready =
    List.filter
      (fun ((chat : Projects.Places.chat), _) ->
        (not (List.mem chat.session t.releasing))
        &&
        match chat.session with
        | Thread_session { conversation = Conversation_id key } ->
            Result.fold ~error:(fun _ -> false) ~ok:(fun id -> Option.is_some (Chat.Ledger.conversation ledger id)) (Chat.Ulid.of_string key)
        | Goal_session _ -> false)
      (Projects.Places.waiting (Projects.Places.read ~home:t.machine.data) ~project:(Projects.Project.key t.this))
  in
  t.releasing <- List.map (fun ((chat : Projects.Places.chat), _) -> chat.session) ready @ t.releasing;
  Lwt_list.iter_s
    (fun ((chat : Projects.Places.chat), message) ->
      Result.fold ~error:(fun _ -> Lwt.return_unit) ~ok:(fun () -> send chat.session message) (noted t [ Released { chat } ]))
    ready

let waits t session (queued : Projects.Places.queued) =
  ignore
    (Log.append t.log ~session:t.session
       (Chat_queued
          {
            chat = session;
            by = queued.by;
            text = queued.message.text;
            attachments = (match queued.message.attachments with [] -> None | attachments -> Some attachments);
            before = None;
          }))

type sent = Taken | Began of posted

let sent t ~author ~by ~attachments ~context ~(delivery : Protocol.chat_delivery option) conversation text =
  let session = Protocol.Thread_session { conversation } in
  let steered () =
    Option.map
      (Lwt.map (Result.map (fun () -> Taken)))
      (match delivery with None | Some Send_now -> steer t ~author conversation text | Some (After_turn | Send_queued _ | Raise_queued _ | Remove_queued _) -> None)
  in
  let first_in_line () =
    let first =
      List.find_map
        (fun (item : Chats.Delivery.message) -> match item.phase with Pending when item.chat = session -> Some item.number | Pending | Dispatching | Failed _ -> None)
        (Chats.Delivery.of_events (Log.since t.log 0))
    in
    ignore
      (Log.append t.log ~session:t.session
         (Chat_queued { chat = session; by; text; attachments = (match attachments with [] -> None | _ :: _ -> Some attachments); before = first }));
    Lwt.return_ok Taken
  in
  let last_in_line () =
    waits t session { by; message = { text; attachments } };
    Lwt.return_ok Taken
  in
  match (steered (), delivery, chat_state t session) with
  | Some steered, _, _ -> steered
  | None, None, Some (Chat_working _ | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _) -> last_in_line ()
  | None, _, _ -> (
      let* began =
        Result.fold
          ~error:(fun problem -> Lwt.return_error (Refused problem))
          ~ok:(fun found -> posted t ~author ~context ~words:Saying (Following found) text)
          (found t conversation)
      in
      match began with
      | Ok posted -> Lwt.return_ok (Began posted)
      | Error (Refused problem) -> Lwt.return_error problem
      | Error Under_way ->
          (match (steered (), delivery) with
          | Some steered, _ -> steered
          | None, None -> last_in_line ()
          | None, Some _ -> first_in_line ()))

module Deliveries = struct
  type t = {
    log : Log.t;
    session : Protocol.session_id;
    state : Protocol.session_ref -> Protocol.chat_state option;
    send : Chats.Delivery.message -> Protocol.chat_delivery -> Protocol.reply Lwt.t;
  }

  let create log ~session ~state ~send = { log; session; state; send }
  let finished t number failure = ignore (Log.append t.log ~session:t.session (Chat_queue_finished { number; failure; withdrawn = None }))

  let sent t (item : Chats.Delivery.message) delivery =
    ignore (Log.append t.log ~session:t.session (Chat_queue_started { number = item.number }));
    let could_not = "The core could not send this queued message." in
    let+ answered = Lwt.catch (fun () -> t.send item delivery) (fun _ -> Lwt.return (Protocol.Problem { problem = Correction_refused { report = could_not } })) in
    finished t item.number
      (match answered with
      | Chat_opened _ | Problem { problem = Heard_unanswered _ } -> None
      | Problem { problem = Model_not_configured { setup = Helpers_need_key } } -> Some Model.helpers_need_key
      | Problem { problem = Model_not_configured _ } -> Some "Choose a model before sending this message."
      | Problem { problem = Correction_refused { report } } -> Some report
      | _ -> Some could_not);
    answered

  let run t =
    let queued () = Chats.Delivery.of_events (Log.since t.log 0) in
    List.iter
      (fun (item : Chats.Delivery.message) ->
        match item.phase with
        | Dispatching -> finished t item.number (Some "The core restarted while sending this queued message.")
        | Pending | Failed _ -> ())
      (queued ());
    let rec drain () =
      let seen = Log.last t.log in
      let pending = List.filter (fun (item : Chats.Delivery.message) -> item.phase = Pending) (queued ()) in
      let ready =
        List.find_map
          (fun (item : Chats.Delivery.message) ->
            match t.state item.chat with
            | Some (Chat_working _ | Chat_needs_you _ | Chat_needs_run _ | Chat_needs_capability _ | Chat_needs_consent _) -> None
            | Some (Chat_done | Chat_failed | Chat_idle) -> Some (`Send item)
            | None -> Some (`Gone item.number))
          pending
      in
      match ready with
      | None ->
          let wake = function
            | Protocol.Chat_queued _ -> Some ()
            | (Goal_ended _ | Decision_answered _ | Question_answered _ | Question_failed _ | Groom_changed _ | Room_turn_ended _) when pending <> [] -> Some ()
            | _ -> None
          in
          let* () = Log.awaited t.log ~from:seen wake in
          let* () = Lwt.pause () in
          drain ()
      | Some (`Gone number) ->
          finished t number (Some "This chat is no longer available.");
          drain ()
      | Some (`Send item) ->
          let* (_ : Protocol.reply) = sent t item After_turn in
          let* () = Lwt.pause () in
          drain ()
    in
    drain ()
end

let forwarded t session (queued : Projects.Places.queued) =
  let here = chat_of t session in
  match Projects.Places.filing (Projects.Places.read ~home:t.machine.data) here with
  | Some (Filing_left { into }) ->
      Some (noted t [ Queued { chat = { here with project = into }; by = queued.by; text = queued.message.text; attachments = queued.message.attachments } ])
  | Some (Filing_kept | Filing_arrived _) | None -> None

let checked_out t session =
  let+ _, place = placing t in
  ignore (Log.append t.log ~session:t.session (Chat_placed { session; place = (let where, _, _ = place session in where) }))

let worktree_made t session ~base branch =
  let* made = Projects.Ownership.make ~home:t.machine.data t.this ~chat:session ~base branch in
  match made with
  | Error (`Git report) -> Lwt.return_error (refused (Place_git_failed { report }))
  | Ok made -> (
      match noted t [ Made made; Checked_out { chat = chat_of t session; path = made.path } ] with
      | Error problem -> Lwt.return_error problem
      | Ok () -> Lwt.map (fun () -> Ok made) (checked_out t session))

let placed t (session : Protocol.session_ref) (change : Protocol.place_change) =
  let known = match session with Thread_session { conversation } -> Result.map ignore (found t conversation) | Goal_session { goal } -> Option.to_result ~none:(Protocol.Goal_not_found { goal }) (Option.map ignore (chat_state t session)) in
  match (known, change) with
  | Error problem, _ -> Lwt.return_error problem
  | Ok (), Change_checkout { path } -> (
      let* listed = Projects.Project.checkouts t.this in
      match List.find_opt (fun (checkout : Projects.Checkout.t) -> real checkout.path = real path) (Result.value ~default:[] listed) with
      | None -> Lwt.return_error (refused (Unknown_checkout { path }))
      | Some checkout -> (
          match noted t [ Checked_out { chat = chat_of t session; path = real checkout.path } ] with
          | Error problem -> Lwt.return_error problem
          | Ok () -> Lwt.map Result.ok (checked_out t session)))
  | Ok (), Change_new_worktree { name; base } -> (
      match Projects.Ownership.Branch.of_string name with
      | Error (`Branch name) -> Lwt.return_error (refused (Bad_branch_name { name }))
      | Ok branch -> Lwt.map (Result.map ignore) (worktree_made t session ~base branch))
  | Ok (), Change_move { folder } -> moved t session ~into:folder ~arrival:(Brought { by = Moved_by_person; handed = None })
  | Ok (), Change_keep_general -> (
      Option.fold ~none:(Lwt.return_error (refused Not_filed_by_model))
        ~some:(fun general -> moved t session ~into:general ~arrival:(Brought { by = Moved_by_person; handed = None }))
        (Projects.Places.returnable (Projects.Places.read ~home:t.machine.data) (chat_of t session)))

let retired t path (claim : Protocol.worktree_work) =
  let path = real path in
  let owner = Projects.Places.owner (Projects.Places.read ~home:t.machine.data) path in
  let* changes = Projects.Ownership.changes path in
  let* work =
    match owner with
    | Persons -> Lwt.return Projects.Ownership.Open
    | Made_for made -> Projects.Ownership.work made (match claim with Work_discarded -> `Discarded | Work_merged -> `Claimed_merged)
  in
  match (changes, Projects.Ownership.verdict owner work (Result.value ~default:Projects.Ownership.Clean changes)) with
  | Error (`Git report), _ -> Lwt.return_error (refused (Place_git_failed { report }))
  | Ok _, Keep Persons_worktree -> Lwt.return_error (refused Persons_worktree)
  | Ok _, Keep Work_open -> Lwt.return_error (refused Work_open)
  | Ok _, Keep (Has_changes files) -> Lwt.return_error (refused (Has_changes { files }))
  | Ok _, Remove removable -> (
      let* removed = Projects.Ownership.remove removable in
      match removed with
      | Error (`Git report) -> Lwt.return_error (refused (Place_git_failed { report }))
      | Ok made ->
          Lwt.return
            (Result.map
               (fun () -> ignore (Log.append t.log ~session:t.session (Worktree_retired { path = made.path; work = claim })))
               (noted t [ Retired { path = made.path } ])))

let unbranched t ({ thread; path } : Agents.unbranching) =
  let session = Protocol.Thread_session { conversation = thread } in
  let path = real path in
  let* listed = Projects.Project.checkouts t.this in
  match listed with
  | Error (`Checkout _ | `Git _) -> Lwt.return_error ("TeaIDE could not list the worktrees of " ^ Projects.Project.name t.this ^ ".")
  | Ok checkouts -> (
      let named = String.concat ", " (List.map (fun (checkout : Projects.Checkout.t) -> checkout.path) checkouts) in
      let main = List.find_opt (fun (checkout : Projects.Checkout.t) -> checkout.kind = Main_folder) checkouts in
      match List.find_opt (fun (checkout : Projects.Checkout.t) -> real checkout.path = path) checkouts with
      | None -> Lwt.return_error (path ^ " is no worktree of " ^ Projects.Project.name t.this ^ ". Its checkouts: " ^ named ^ ".")
      | Some { kind = Main_folder; _ } -> Lwt.return_error (path ^ " is the project's main folder; it stays.")
      | Some { kind = Worktree; _ } when String.starts_with ~prefix:(real (Filename.concat t.project ".teaide") ^ "/") path ->
          Lwt.return_error (path ^ " is a worktree TeaIDE runs work in; it goes by itself when that work ends.")
      | Some { kind = Worktree; _ } -> (
          let places = Projects.Places.read ~home:t.machine.data in
          let sitting = Projects.Places.chats_in places ~at:(fun stored -> real stored = path) in
          let asking = chat_of t session in
          match (List.filter (fun chat -> chat <> asking) sitting, main) with
          | _ :: _ as others, _ ->
              Lwt.return_error
                (Printf.sprintf "%d other chat%s work%s in %s; it stays until %s elsewhere." (List.length others)
                   (match others with [ _ ] -> "" | _ -> "s") (match others with [ _ ] -> "s" | _ -> "") path
                   (match others with [ _ ] -> "that chat moves" | _ -> "they move"))
          | [], None -> Lwt.return_error ("TeaIDE found no main folder of " ^ Projects.Project.name t.this ^ ".")
          | [], Some main -> (
              let* changes = Projects.Ownership.changes path in
              match changes with
              | Error (`Git report) -> Lwt.return_error report
              | Ok (Uncommitted files) ->
                  Lwt.return_error
                    (Printf.sprintf "%s has %d uncommitted change%s; it stays. Ask the person whether to commit or drop them." path files (match files with 1 -> "" | _ -> "s"))
              | Ok Clean -> (
                  let moved = List.mem asking sitting in
                  let left = match moved with true -> noted t [ Checked_out { chat = asking; path = real main.path } ] | false -> Ok () in
                  match left with
                  | Error _ -> Lwt.return_error ("TeaIDE could not move this chat out of " ^ path ^ ".")
                  | Ok () -> (
                      let* () = match moved with true -> checked_out t session | false -> Lwt.return_unit in
                      let* removed = Projects.Ownership.asked_away t.this (Projects.Places.owner places path) path in
                      match removed with
                      | Error (`Git report) -> Lwt.return_error report
                      | Ok () ->
                          ignore (noted t [ Retired { path } ]);
                          Lwt.return_ok
                            ("Removed the worktree " ^ path ^ "; its branch stays in git."
                            ^ (match moved with true -> " This chat was in it, so it is now in the main folder " ^ main.path ^ "." | false -> "")))))))

let known t =
  let places = Projects.Places.read ~home:t.machine.data in
  let folders = List.sort_uniq String.compare (List.map real (t.project :: t.machine.general :: t.machine.registered ())) in
  let projects =
    List.fold_left
      (fun kept project -> if List.exists (fun other -> Projects.Project.key other = Projects.Project.key project) kept then kept else kept @ [ project ])
      []
      (List.filter_map (fun folder -> Result.to_option (Projects.Project.of_folder ~general:t.machine.general folder)) folders)
  in
  let+ described = Lwt_list.map_s (fun project -> Lwt.map snd (described_project places project)) projects in
  Projects.Window.projects (Projects.Listing.read ~home:t.machine.data) described

let handed t (moving : Agents.moving) =
  let* known = known t in
  let folder =
    match moving.into with
    | Named name ->
        let named (project : Protocol.chat_project) = String.lowercase_ascii project.name = String.lowercase_ascii name in
        let here, others = List.partition (fun (project : Protocol.chat_project) -> project.key = Projects.Project.key t.this) known in
        let checkouts projects = List.concat_map (fun (project : Protocol.chat_project) -> Projects.Checkout.called name project.checkouts) projects in
        (match (List.find_opt named known, checkouts here, checkouts others) with
        | Some project, _, _ -> Ok (`Project project.folder)
        | None, [ found ], _ | None, [], [ found ] -> Ok (`Checkout found.path)
        | None, [], [] ->
            Error
              ("TeaIDE lists no project, worktree or branch called " ^ name
             ^ ". Look for it with git worktree list in this project, or with findProject, then call moveChat with its whole folder.")
        | None, (_ :: _ as found), _ | None, [], found ->
            Error
              ("Several checkouts are called " ^ name ^ ": "
              ^ String.concat ", " (List.map (fun (checkout : Protocol.checkout) -> checkout.path) found)
              ^ ". Ask the person which one, then call moveChat with its folder."))
    | Folder place -> (
        let path = Projects.Scope.path place in
        match Projects.Scope.of_environment () with
        | Scratch _ -> Ok (`Checkout path)
        | Person _ ->
            Option.to_result ~none:"Use find_project under that folder to request access before moving the chat."
              (Option.map (fun place -> `Checkout (Projects.Scope.path place)) (Projects.Project.permitted ~general:t.machine.general ~known:(List.map real (t.project :: t.machine.registered ())) place)))
  in
  let session = Protocol.Thread_session { conversation = moving.thread } in
  match
    Result.bind folder (fun ((`Project folder | `Checkout folder) as found) ->
        Result.map
          (fun destination -> (found, destination))
          (Result.map_error (fun (`Project path) -> "There is no project at " ^ path ^ ".") (Projects.Project.of_folder ~general:t.machine.general folder)))
  with
  | Error why -> Lwt.return_error why
  | Ok (((`Project folder | `Checkout folder) as found), destination) when Projects.Project.key destination = Projects.Project.key t.this -> (
      let project = Projects.Project.name destination in
      let* listed = Projects.Project.checkouts destination in
      let* _, place = placing t in
      let _, _, current = place session in
      match (found, Projects.Checkout.holding folder (Result.value ~default:[] listed)) with
      | `Checkout _, Some checkout when real checkout.path <> real current.path ->
          Lwt.map
            (Result.fold
               ~ok:(fun () -> Ok (Agents.Checked_out_in { project; path = checkout.path }))
               ~error:(fun problem -> Error (plainly problem)))
            (placed t session (Change_checkout { path = checkout.path }))
      | (`Project _ | `Checkout _), (Some _ | None) -> Lwt.return_ok (Agents.Already_in project))
  | Ok ((`Project folder | `Checkout folder), destination) ->
      Lwt.map
        (Result.fold
           ~ok:(fun () -> Ok (Agents.Moved_into (Projects.Project.name destination)))
           ~error:(fun problem -> Error (plainly problem)))
        (moved t session ~into:folder
           ~arrival:
             (Brought
                {
                  by = Moved_by_model;
                  handed = Some { message = moving.handed; taken = Option.bind moving.taken (fun turn -> Result.to_option (Chat.Ulid.of_string turn)) };
                }))

let branched t ({ thread; worktree = { base; name } } : Agents.branching) =
  let session = Protocol.Thread_session { conversation = thread } in
  let* resolved =
    match base with
    | From branch -> Lwt.return_ok (Projects.Ownership.Branch.to_string branch)
    | Default_branch -> Lwt.map (Result.map_error (fun (`Git report) -> report)) (Projects.Ownership.default_base t.this)
  in
  match resolved with
  | Error report -> Lwt.return_error report
  | Ok base ->
      let* branch =
        match name with
        | Called branch -> Lwt.return branch
        | After_chat -> Projects.Ownership.named t.this (Result.fold ~ok:(fun (conversation : Chat.Conversation.t) -> conversation.title) ~error:(fun _ -> "") (found t thread))
      in
      Lwt.map
        (Result.map_error plainly)
        (worktree_made t session ~base branch)

let meant t ~owner ~thread ~turn model =
  let session = Protocol.Thread_session { conversation = thread } in
  let+ _ = Model.offered ~project:t.project in
  let candidates = Model.pickable ~project:t.project session in
  let listed (candidates : Protocol.configured_model Model_name.candidate list) =
    String.concat ", " (List.sort_uniq String.compare (List.map (fun ({ code; name; _ } : _ Model_name.candidate) -> if String.equal code name then code else code ^ " (" ^ name ^ ")") (Model_name.distinct candidates)))
  in
  let affordable ({ name; pick; _ } as candidate : Protocol.configured_model Model_name.candidate) =
    let asker =
      match
        Option.bind (Result.to_option (found t thread)) (fun (conversation : Chat.Conversation.t) ->
            List.find_opt (fun (said : Chat.Conversation.turn) -> String.equal (Chat.Ulid.to_string said.id) turn) conversation.turns)
      with
      | Some said when String.equal (Chat.Author.key said.author) (Chat.Author.key owner) -> `Owner
      | Some _ | None -> `Someone_else
    in
    Result.bind
      (Option.to_result ~none:(name ^ " is not set up in this project.") (Model.agent_of ~project:t.project pick))
      (fun (agent : Model.agent) ->
        Result.fold
          ~ok:(fun (_ : Backing.answering) -> Ok (candidate, agent))
          ~error:(fun plan -> Error (Backing.owner_only plan ~owner:(match owner with Chat.Author.Person { name; _ } -> name | Assistant { model } -> model)))
          (Backing.answering (Model.backing agent.model) ~asker))
  in
  match Model_name.meant model candidates with
  | Nobody -> Error ("No model called " ^ model ^ " is set up here. There are: " ^ listed candidates ^ ". If one of them is meant, call again with its code; otherwise tell the person.")
  | Several several -> Error (model ^ " fits several models: " ^ listed several ^ ". Call again with the code of the one the person means, or ask them.")
  | One candidate -> affordable candidate

let switched t ~owner ({ thread; turn; model } : Agents.switching) =
  let session = Protocol.Thread_session { conversation = thread } in
  let had = Option.fold ~none:[] ~some:(fun { had; _ } -> had) (Hashtbl.find_opt t.models turn) in
  let+ meant = meant t ~owner ~thread ~turn model in
  let now_on = Model.current ~project:t.project session in
  Result.bind meant (function
    | ({ name; pick; _ } : _ Model_name.candidate), _ when now_on = Some pick -> Ok (Agents.Already_on name)
    | { name; pick; _ }, _ when List.mem pick had -> Error (name ^ " had this message already. Go on with it here, on this model.")
    | { name; pick; _ }, _ ->
        Result.map
          (fun () ->
            Hashtbl.replace t.models turn { had = pick :: Option.to_list now_on @ had; next = Some name };
            Agents.Switched_to name)
          (Model.pick ~project:t.project session pick))

let hired t ~owner ({ thread; turn; first; rest } : Agents.crew) =
  let session = Protocol.Thread_session { conversation = thread } in
  let ( let** ) = Lwt_result.bind in
  let own () =
    Option.to_result ~none:"This chat has no model yet."
      (Option.map
         (fun (agent : Model.agent) ->
           let pick = Model.current ~project:t.project session in
           let named = List.find_opt (fun (candidate : _ Model_name.candidate) -> Some candidate.pick = pick) (Model.pickable ~project:t.project session) in
           (Option.fold ~none:agent.label ~some:(fun (candidate : _ Model_name.candidate) -> candidate.name) named, agent))
         (Model.chat_agent ~project:t.project session))
  in
  let hire ({ called; task; on } : Projects.Lookup.helper) =
    Lwt.map
      (Result.map (fun (named, (agent : Model.agent)) -> { Agents.called; task; named; brand = agent.brand; hired = agent.model }))
      (Option.fold on ~none:(Lwt.return (own ()))
         ~some:(fun model -> Lwt.map (Result.map (fun ((candidate : _ Model_name.candidate), agent) -> (candidate.name, agent))) (meant t ~owner ~thread ~turn model)))
  in
  let** first = hire first in
  let rec hire_all = function
    | [] -> Lwt.return_ok []
    | helper :: rest ->
        let** hired = hire helper in
        Lwt_result.map (List.cons hired) (hire_all rest)
  in
  Lwt_result.map (fun rest -> (first, rest)) (hire_all rest)

let reviewed t ({ thread; part } : Agents.reviewing) =
  let session = Protocol.Thread_session { conversation = thread } in
  let ( let** ) = Lwt_result.bind in
  let opened link =
    let explained answer = Lwt.map (Result.map_error (fun (`Pull_checkout error) -> Projects.Pull_checkout.explained error)) answer in
    let** source = explained (Projects.Pull_checkout.source t.this link) in
    let** told = Lwt.map (Result.map_error (fun (`Github error) -> Pull_github.explained error)) (Pull_github.told source.repository source.number) in
    let** { from; commit } = explained (Projects.Pull_checkout.fetched t.this source ~base_commit:told.base_commit) in
    let repository = Pull_link.Repository.path source.repository in
    let* _, place = placing t in
    let _, _, (checkout : Projects.Checkout.t) = place session in
    let* standing_there =
      match Pull_review.of_events session (Log.since t.log 0) with
      | Some { pull; _ } when pull.repository = repository && pull.number = source.number && real checkout.path = pull.folder ->
          Lwt.map (Option.map (fun () -> pull.folder)) (Projects.Pull_checkout.advanced ~folder:pull.folder ~from:pull.commit ~into:commit)
      | Some _ | None -> Lwt.return_none
    in
    Lwt_result.map
      (fun folder ->
        let pull : Protocol.pulled =
          {
            host = source.repository.host;
            repository;
            number = source.number;
            title = told.title;
            author = told.author;
            base = told.base;
            head = told.head;
            url = told.url;
            checks = told.checks;
            from;
            commit;
            folder;
          }
        in
        ignore (Log.append t.log ~session:t.session (Pull_review_opened { session; pull }));
        Agents.Pull_opened pull)
      (match standing_there with
      | Some folder -> Lwt.return_ok folder
      | None ->
          let* branch = Projects.Ownership.named t.this (Printf.sprintf "pull %d" source.number) in
          Lwt.map (Result.fold ~ok:(fun (made : Projects.Ownership.made) -> Ok made.path) ~error:(fun problem -> Error (plainly problem))) (worktree_made t session ~base:commit branch))
  in
  let suggested ({ answer; words; comments } : Projects.Lookup.suggestion) =
    match review_of t session with
    | Error _ -> Lwt.return_error "this chat has no pull request open: call open_pull_request first"
    | Ok review ->
        let by = Protocol.Remark_by_model { name = Option.fold ~none:"The agent" ~some:(fun (agent : Model.agent) -> agent.name) (Model.chat_agent ~project:t.project session) } in
        let+ taken, left =
          Lwt_list.fold_left_s
            (fun (taken, left) ({ path; line; text } : Projects.Lookup.comment) ->
              let known = List.exists (fun (remark : Protocol.pull_remark) -> remark.path = path && remark.line = line && String.equal remark.text text) review.remarks in
              let+ places = Projects.Pull_checkout.places t.this (commits review.pull) path in
              let number = match line with Old_line { line } | New_line { line } -> line in
              match (known, Pull_places.placed places line) with
              | true, _ -> (taken, Printf.sprintf "%s:%d is in the review already." path number :: left)
              | false, None -> (taken, Printf.sprintf "%s:%d is no line the pull request's diff shows." path number :: left)
              | false, Some _ ->
                  let remark = Protocol.Remark_id (Printf.sprintf "r%d" (Log.last t.log + 1)) in
                  ignore (Log.append t.log ~session:t.session (Pull_review_remarked { session; remark = { remark; by; path; line; text; standing = Remark_unsent } }));
                  (taken + 1, left))
            (0, []) comments
        in
        ignore (Log.append t.log ~session:t.session (Pull_review_worded { session; answer; words }));
        Ok (Agents.Review_grown { taken; left = List.rev left })
  in
  match part with Opens link -> opened link | Suggests suggestion -> suggested suggestion

let window t ~viewer =
  let+ this, own = own_rows t ~viewer in
  let listed = Projects.Listing.read ~home:t.machine.data in
  let chats = Projects.Window.merged ~this ~own listed ~known:(this :: List.map fst listed) (Projects.Places.read ~home:t.machine.data) in
  (Wire.chats_to_json { chats } :> Yojson.Safe.t)

let reach t key =
  match key = Projects.Project.key t.this with
  | true -> Lwt.return_ok Projects.Core.Here
  | false ->
      let resolve opening =
        Lwt.map (Result.map_error (fun { named; cause; report } -> Protocol.Project_unopened { key; project = named; cause; report })) (Lwt.protected opening)
      in
      match Hashtbl.find_opt t.opening key with
      | Some pending -> resolve pending
      | None ->
          let* known = known t in
          match List.find_opt (fun (project : Protocol.chat_project) -> project.key = key) known with
          | None -> Lwt.return_error (Protocol.Project_unopened { key; project = key; cause = Project_unknown; report = "TeaIDE knows no project " ^ key ^ " on this machine." })
          | Some project -> resolve (started_core t ~name:project.name project.folder)

let projects t =
  let+ described = known t in
  (Wire.projects_to_json { projects = described; this = Projects.Project.key t.this; home = Option.value ~default:"" (Sys.getenv_opt "HOME") }
   :> Yojson.Safe.t)

let watch t ~owner ~arrived =
  let rec imported () =
    ignore (Chat.Store.import t.store);
    let* () = release t arrived in
    List.iter
      (fun ((chat : Projects.Places.chat), (queued : Projects.Places.queued)) -> Result.iter (fun () -> waits t chat.session queued) (noted t [ Unqueued { chat } ]))
      (Projects.Places.queued (Projects.Places.read ~home:t.machine.data) ~project:(Projects.Project.key t.this));
    let* () = Duration.sleep (Duration.of_seconds 2.) in
    imported ()
  in
  let since = Log.last t.log in
  let goals = Hashtbl.create 8 in
  let link goal worktree branch =
    List.iter
      (fun id ->
        match (Chat.Event.place ~worktree:(if t.here = "." then worktree else t.here ^ "/" ^ worktree) ~branch:(Some branch), Chat.Ledger.conversation (Chat.Store.ledger t.store) id) with
        | Ok place, Some conversation when not (List.mem place conversation.linked) -> ignore (kept t id [ event t ~author:owner id (Linked place) ])
        | Ok _, (Some _ | None) | Error (`Event _), _ -> ())
      (Option.value ~default:[] (Hashtbl.find_opt goals goal))
  in
  let rec followed seen =
    let* events = Log.after t.log seen in
    List.iter
      (fun (event : Protocol.event) ->
        match event.body with
        | Goal_contexted { goal = Goal_id goal; items } ->
            Hashtbl.replace goals goal
              (List.filter_map
                 (fun (item : Protocol.context_item) ->
                   match item.source with Of_conversation { conversation = Conversation_id key } -> Result.to_option (Chat.Ulid.of_string key) | _ -> None)
                 items)
        | Goal_launched { goal = Goal_id goal; branch; _ } -> link goal (".teaide/worktrees/" ^ goal) branch
        | Agent_spawned { agent = Agent_id agent; goal = Goal_id goal; parent = Some _; _ } ->
            link goal (".teaide/worktrees/" ^ goal ^ "-" ^ agent) ("teaide/" ^ goal ^ "-" ^ agent)
        | Goal_ended { goal; _ } when event.seq > since ->
            Option.iter
              (fun (conversation, folder) ->
                Lwt.async (fun () ->
                    Lwt.map ignore (moved t (Thread_session { conversation }) ~into:folder ~arrival:(Brought { by = Moved_by_model; handed = None }))))
              (Chats.opened (chats t) goal)
        | _ -> ())
      events;
    followed (seen + List.length events)
  in
  let rec listed () =
    let seen = Log.last t.log in
    let* _ = chat_rows t ~viewer:owner in
    let* () = Lwt.pick [ Lwt.map ignore (Log.after t.log seen); grown t ] in
    let* () = Duration.sleep (Duration.of_seconds 1.) in
    listed ()
  in
  Lwt.join [ imported (); followed 0; listed () ]
