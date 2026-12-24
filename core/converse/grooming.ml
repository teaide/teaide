let ( let* ) = Lwt.bind

type running = { mutable thoughts : Agents.thought list }

type t = {
  log : Log.t;
  session : Protocol.session_id;
  project : string;
  agents : Agents.t;
  running : (Protocol.groom_id, running) Hashtbl.t;
  places : (string, Native_session.place) Hashtbl.t;  (** Where each seat's session stands, by the seat's key. *)
}

type given = { where : Agents.where; recalled : string; context : Assist.Context.resolved list }
type table = { first : Model.agent; second : Model.agent; partner : Protocol.configured_model }
type next = Settled | Says of { said : string; told : string; sent : unit -> unit }

let moved t (groom : Protocol.groom) stage = ignore (Log.append t.log ~session:t.session (Groom_changed { groom = { groom with stage } }))

let create log ~session ~project ~agents =
  let t = { log; session; project; agents; running = Hashtbl.create 4; places = Hashtbl.create 4 } in
  List.iter
    (fun (_, (groom : Protocol.groom)) ->
      match Groom.standing groom with
      | Under_way _ -> moved t groom (Groom_failed { who = First_seat; fault = Ask_not_started { report = "TeaIDE restarted while the models were thinking." } })
      | Awaits_person | Over -> ())
    (Groom.of_events (Log.since log 0));
  t

let unready = Protocol.Correction_refused { report = "Choose a model for this chat first." }

let own t session =
  Result.bind
    (Result.map_error (fun (`Model setup) -> Protocol.Model_not_configured { setup }) (Model.read_for ~project:t.project (Some session)))
    (fun (_ : Model.t) -> Option.to_result ~none:unready (Model.chat_agent ~project:t.project session))

let seated t session partner =
  Result.bind (own t session) (fun first ->
      Result.map
        (fun second -> { first; second; partner })
        (Option.to_result ~none:(Protocol.Correction_refused { report = "This model is not set up in the project." }) (Model.connected ~project:t.project partner)))

let partner t session named =
  let connections = Model.connections ~project:t.project in
  Result.bind
    (Result.map_error (fun _ -> "this chat has no model that could think the task through") (own t session))
    (fun first ->
      let other (_, (agent : Model.agent)) = not (String.equal agent.name first.name) in
      let chosen =
        Option.fold
          ~none:(Option.fold ~none:(List.nth_opt connections 0) ~some:Option.some (List.find_opt other connections))
          ~some:(fun name ->
            let name = String.lowercase_ascii name in
            List.find_opt
              (fun (_, (agent : Model.agent)) ->
                List.exists (fun known -> String.equal (String.lowercase_ascii known) name || String.starts_with ~prefix:name (String.lowercase_ascii known)) [ agent.name; agent.label; agent.brand ])
              connections)
          named
      in
      Option.to_result
        ~none:
          (match connections with
          | [] -> "no model is set up that could be the second one"
          | _ :: _ -> "no such model is set up; these are: " ^ String.concat ", " (List.map (fun (_, (agent : Model.agent)) -> agent.name) connections))
        (Option.map (fun (partner, second) -> { first; second; partner }) chosen))

let laid table ~conversation ~turn words stage =
  let side (agent : Model.agent) = { Protocol.name = agent.name; brand = agent.brand } in
  let { Groom.first; second } = Groom.sides ~first:(side table.first) ~second:(side table.second) in
  { Protocol.groom = Groom_id (Chat.Ulid.to_string (Chat.Ulid.fresh ~time:(Instant.to_ms (Instant.now ())))); conversation; turn; after = turn; words; first; second; partner = table.partner; stage }

let offered t table ~conversation ~turn words = moved t (laid table ~conversation ~turn words Groom_offered) Groom_offered

let model table = function Protocol.First_seat -> table.first.model | Second_seat -> table.second.model

(** A step of a groom that ended early: stopped by the person, or failed at one of the seats. *)
type broken = Halted | Failed of { who : Protocol.groom_seat; fault : Protocol.question_fault }

let going t (groom : Protocol.groom) run chain =
  Hashtbl.replace t.running groom.groom run;
  Lwt.async (fun () ->
      Lwt.finalize
        (fun () ->
          let* ended = Lwt.catch chain (fun raised -> Lwt.return_error (Failed { who = First_seat; fault = Ask_crashed { reason = Printexc.to_string raised } })) in
          (match (ended, Hashtbl.find_opt t.running groom.groom) with
          | Ok stage, Some held when held == run -> moved t groom stage
          | Error (Failed { who; fault }), Some held when held == run -> moved t groom (Groom_failed { who; fault })
          | (Ok _ | Error (Halted | Failed _)), (Some _ | None) -> ());
          Lwt.return_unit)
        (fun () ->
          Option.iter (fun held -> if held == run then Hashtbl.remove t.running groom.groom) (Hashtbl.find_opt t.running groom.groom);
          Lwt.return_unit))

let asked t given table (groom : Protocol.groom) run seat ~stepped prompt =
  let (Protocol.Groom_id key) = groom.groom in
  let place = Printf.sprintf "groom:%s:%s" key (Protocol.groom_seat_name seat) in
  let shown = ref 0. in
  let thought =
    Agents.think t.agents
      {
        where = given.where;
        context = given.context;
        seat = place;
        model = model table seat;
        next = Option.fold ~none:Native_session.Opening ~some:(fun held -> Native_session.Continuing held) (Hashtbl.find_opt t.places place);
        settled = Hashtbl.replace t.places place;
        stepped =
          (fun step ->
            let now = Unix.gettimeofday () in
            if now -. !shown >= 1. then (
              shown := now;
              match Hashtbl.find_opt t.running groom.groom with Some held when held == run -> stepped step | Some _ | None -> ()));
      }
      prompt
  in
  run.thoughts <- thought :: run.thoughts;
  Lwt.map
    (Result.map_error (function Protocol.Ask_stopped { cause = Person_stopped } -> Halted | fault -> Failed { who = seat; fault }))
    thought.said

let shaped t given table groom run ~stepped read prompt =
  let* said = asked t given table groom run First_seat ~stepped prompt in
  match Result.map (fun answer -> (answer, read answer)) said with
  | Error _ as broken -> Lwt.return broken
  | Ok (_, Ok value) -> Lwt.return_ok value
  | Ok (answer, Error (`Groom refusal)) ->
      let* said = asked t given table groom run First_seat ~stepped (String.concat "\n\n" [ prompt; "You answered:\n" ^ answer; Groom.again refusal ]) in
      Lwt.return
        (Result.bind said (fun answer ->
             Result.map_error (fun (`Groom refusal) -> Failed { who = First_seat; fault = Ask_crashed { reason = Groom.explained refusal } }) (read answer)))

let writing t given table (groom : Protocol.groom) run talk reply =
  moved t groom (Groom_writing { talk; step = None });
  Lwt.map
    (Result.map (fun task -> Protocol.Groom_ready { talk; task }))
    (shaped t given table groom run
       ~stepped:(fun step -> moved t groom (Groom_writing { talk; step = Some step }))
       Groom.written
       (Groom.writing ~words:groom.words talk reply))

let written t given table (groom : Protocol.groom) talk reply =
  let run = { thoughts = [] } in
  going t groom run (fun () -> writing t given table groom run talk reply)

let read t given table (groom : Protocol.groom) =
  let run = { thoughts = [] } in
  let one = ref (Protocol.Groom_drafting { step = None }) and two = ref (Protocol.Groom_drafting { step = None }) in
  let pair = { Groom.first = groom.first; second = groom.second } in
  let told () = moved t groom (Groom_reading { first = !one; second = !two }) in
  let drafted seat held =
    let noted draft =
      held := draft;
      match Hashtbl.find_opt t.running groom.groom with Some current when current == run -> told () | Some _ | None -> ()
    in
    let* said =
      asked t given table groom run seat
        ~stepped:(fun step -> noted (Protocol.Groom_drafting { step = Some step }))
        (Groom.drafting pair seat ~recalled:given.recalled groom.words)
    in
    (match said with
    | Ok draft -> noted (Groom_drafted { draft })
    | Error (Halted | Failed _) -> List.iter (fun (thought : Agents.thought) -> thought.stop ()) run.thoughts);
    Lwt.return said
  in
  told ();
  going t groom run (fun () ->
      let* one, two = Lwt.both (drafted First_seat one) (drafted Second_seat two) in
      match (one, two) with
      | Error (Failed _ as broken), _ | _, Error (Failed _ as broken) | Error (Halted as broken), _ | _, Error (Halted as broken) -> Lwt.return_error broken
      | Ok one, Ok two -> (
          let compared step = moved t groom (Groom_comparing { step }) in
          compared None;
          let* talk =
            shaped t given table groom run ~stepped:(fun step -> compared (Some step)) Groom.compared (Groom.comparing pair ~words:groom.words { one; two })
          in
          match talk with
          | Error _ as broken -> Lwt.return broken
          | Ok ({ questions = _ :: _; _ } as talk) -> Lwt.return_ok (Protocol.Groom_asking { talk })
          | Ok ({ questions = []; _ } as talk) ->
              writing t given table groom run talk (Picked [])))

let begun t table given ~conversation ~turn words =
  read t given table (laid table ~conversation ~turn words Groom_offered)

let latest t conversation =
  List.find_map
    (fun (_, (groom : Protocol.groom)) -> if groom.conversation = conversation then Some groom else None)
    (List.rev (Groom.of_events (Log.since t.log 0)))

let found t conversation id =
  Option.to_result
    ~none:(Protocol.Conversation_not_found { conversation })
    (List.find_map
       (fun (_, (groom : Protocol.groom)) -> if groom.groom = id && groom.conversation = conversation then Some groom else None)
       (Groom.of_events (Log.since t.log 0)))

let stepped t given (groom : Protocol.groom) (step : Protocol.groom_step) =
  let seated go = Result.map (fun table -> go table; Settled) (seated t (Thread_session { conversation = groom.conversation }) groom.partner) in
  match (groom.stage, step) with
  | Groom_offered, Groom_begin -> seated (fun table -> read t given table groom)
  | Groom_offered, Groom_decline ->
      Ok (Says { said = "Start now"; told = "Start now, without a second model. The task:\n" ^ groom.words; sent = (fun () -> moved t groom Groom_declined) })
  | Groom_asking { talk }, Groom_answer { options } ->
      Result.bind
        (Result.map_error (fun (`Groom refusal) -> Protocol.Correction_refused { report = Groom.explained refusal }) (Groom.replied talk options))
        (fun reply -> seated (fun table -> written t given table groom talk reply))
  | Groom_asking { talk }, Groom_decide -> seated (fun table -> written t given table groom talk Left_to_models)
  | Groom_ready { talk = { questions = _ :: _; _ } as talk; _ }, Groom_change ->
      moved t groom (Groom_asking { talk });
      Ok Settled
  | Groom_ready { talk; task }, Groom_start ->
      Ok
        (Says
           {
             said = "Start the task";
             told = "Start this task now and carry it through. It was thought through with me before, so follow it and do not ask about it again:\n\n" ^ Groom.told task;
             sent = (fun () -> moved t groom (Groom_started { talk; task }));
           })
  | (Groom_reading _ | Groom_comparing _ | Groom_writing _), Groom_stop ->
      Option.iter
        (fun run ->
          Hashtbl.remove t.running groom.groom;
          List.iter (fun (thought : Agents.thought) -> thought.stop ()) run.thoughts)
        (Hashtbl.find_opt t.running groom.groom);
      moved t groom Groom_stopped;
      Ok Settled
  | ( ( Groom_offered | Groom_declined | Groom_reading _ | Groom_comparing _ | Groom_asking _ | Groom_writing _ | Groom_ready _ | Groom_started _ | Groom_stopped
      | Groom_failed _ ),
      (Groom_begin | Groom_decline | Groom_answer _ | Groom_decide | Groom_change | Groom_start | Groom_stop) ) ->
      Error (Correction_refused { report = "This task has moved on since." })

let answered t given conversation ~after words =
  Option.bind (latest t conversation) (fun (groom : Protocol.groom) ->
      match groom.stage with
      | Groom_asking { talk } ->
          Option.map
            (fun table -> written t given table { groom with after } talk (In_words words))
            (Result.to_option (seated t (Thread_session { conversation }) groom.partner))
      | Groom_offered | Groom_declined | Groom_reading _ | Groom_comparing _ | Groom_writing _ | Groom_ready _ | Groom_started _ | Groom_stopped | Groom_failed _ -> None)

let pending t conversation =
  Option.bind (latest t conversation) (fun (groom : Protocol.groom) ->
      match groom.stage with
      | Groom_ready { task; _ } -> Some ("Before this, the chat's task was written down and not started yet; it starts only when the person says so:\n\n" ^ Groom.told task)
      | Groom_offered | Groom_declined | Groom_reading _ | Groom_comparing _ | Groom_asking _ | Groom_writing _ | Groom_started _ | Groom_stopped | Groom_failed _ -> None)
