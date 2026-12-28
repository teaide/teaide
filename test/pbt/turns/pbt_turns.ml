(* A chat with a live Claude Code, whatever the person does while it answers: writes on, writes for now or for after the
   turn, stops the turn, and the program dies. Every turn ends, one at a time; the chat works no more; and what the
   person wrote is said once, or refused with a reason, and reaches the program once at most. *)
open QCheck2

(** How Claude Code takes a message, after some milliseconds. *)
type takes = Answers of int | Dies of int | Never_answers [@@deriving show { with_path = false }]

type way = Plainly | Now | After [@@deriving show { with_path = false }]
type step = Write of way * takes | Stop | Pass of int [@@deriving show { with_path = false }]

(** What became of the person's words when they were sent. *)
type sent = Heard | Queued | Refused

let () =
  let step =
    Gen.(
      let takes = oneof_weighted [ (5, map (fun after -> Answers after) (int_range 0 60)); (1, map (fun after -> Dies after) (int_range 0 40)); (1, pure Never_answers) ] in
      oneof_weighted
        [
          (5, map2 (fun way takes -> Write (way, takes)) (oneof_list [ Plainly; Now; After ]) takes);
          (2, pure Stop);
          (3, map (fun ms -> Pass ms) (oneof_list [ 0; 1; 5; 20; 60; 120 ]));
        ])
  in
  Pbt.run
    [
      Test.make ~name:"every turn of a chat ends, one at a time, and what the person wrote is said once or refused" ~count:(Pbt.count 40) ~print:Print.(list show_step)
        Gen.(list_size (int_range 1 9) step)
        (fun steps ->
          let dir = Chat_world.project () in
          let { Chat_world.log; converse; author; deliveries; _ } = Chat_world.started dir in
          let by = Chat_world.by in
          let words at takes =
            let does, after = match takes with Answers after -> ("answers", after) | Dies after -> ("dies", after) | Never_answers -> ("never", 0) in
            Printf.sprintf "word=w%d; does=%s; after=%.3f;" at does (Duration.to_seconds (Duration.of_ms after))
          in
          let bodies () = List.map (fun (event : Protocol.event) -> event.body) (Log.since log 0) in
          let ended question = List.exists (function Protocol.Question_answered { question = known; _ } | Question_failed { question = known; _ } -> known = question | _ -> false) in
          let under_way bodies = List.filter_map (function Protocol.Question_asked { question; _ } when not (ended question bodies) -> Some question | _ -> None) bodies in
          let stop () = List.iter (fun question -> ignore (Converse.stopped converse question)) (under_way (bodies ())) in
          let context = `Null in
          let work =
            let open Lwt.Syntax in
            let* opened = Converse.ask converse ~author ~context (words 0 (Answers 20)) in
            let conversation = match opened with Ok posted -> posted.conversation | Error problem -> failwith (Protocol.problem_name problem) in
            let thread = Protocol.Thread_session { conversation } in
            let state () = Converse.chat_state converse thread in
            let send delivery text = Converse.sent converse ~author ~by ~attachments:[] ~context ~delivery conversation text in
            let loop = Converse.Deliveries.run deliveries in
            let sending = ref [] in
            let* () =
              Lwt_list.iter_s
                (fun (at, step) ->
                  match step with
                  | Pass ms -> Duration.sleep (Duration.of_ms ms)
                  | Stop ->
                      stop ();
                      Lwt.return_unit
                  | Write (way, takes) ->
                      let text = words (at + 1) takes in
                      let went =
                        match way with
                        | After ->
                            Converse.waits converse thread { by; message = { text; attachments = [] } };
                            Lwt.return Queued
                        | (Plainly | Now) as way ->
                            Lwt.map
                              (Result.fold ~ok:(fun (_ : Converse.sent) -> Heard) ~error:(fun _ -> Refused))
                              (send (match way with Now -> Some Protocol.Send_now | Plainly | After -> None) text)
                      in
                      sending := (text, went) :: !sending;
                      Lwt.return_unit)
                (List.mapi (fun at step -> (at, step)) steps)
            in
            let rec quiet () =
              let waits = List.exists (fun (item : Chats.Delivery.message) -> match item.phase with Pending | Dispatching -> true | Failed _ -> false) (Chats.Delivery.of_events (Log.since log 0)) in
              let sleeps = List.exists (fun (_, went) -> Lwt.is_sleeping went) !sending in
              match (state (), waits || sleeps, under_way (bodies ())) with
              | Some (Chat_done | Chat_failed | Chat_idle), false, [] -> Lwt.return `Quiet
              | _ ->
                  let stuck = List.exists (function Write (_, Never_answers) -> true | Write _ | Stop | Pass _ -> false) steps in
                  let* () = Duration.sleep (Duration.of_ms 25) in
                  if stuck && List.length (under_way (bodies ())) > 0 then (
                    let* () = Duration.sleep (Duration.of_ms 250) in
                    stop ();
                    quiet ())
                  else quiet ()
            in
            let* came = Duration.timeout (Duration.of_seconds 12.) ~late:`Never_quiet (quiet ()) in
            let* () = Duration.sleep (Duration.of_ms 30) in
            Lwt.cancel loop;
            let+ sent = Lwt_list.map_p (fun (text, went) -> Lwt.map (fun went -> (text, went)) (Duration.timeout (Duration.of_seconds 1.) ~late:Refused went)) !sending in
            (came, sent, Converse.spoken converse conversation, state ())
          in
          let came, sent, spoken, _ = Lwt_main.run work in
          let all = bodies () in
          let reached = In_channel.with_open_bin (Filename.concat dir "heard") In_channel.input_lines in
          let failed = List.filter_map (fun (item : Chats.Delivery.message) -> match item.phase with Failed _ -> Some item.text | Pending | Dispatching -> None) (Chats.Delivery.of_events (Log.since log 0)) in
          (match came with `Quiet -> () | `Never_quiet -> Test.fail_report "the chat still works, or words still wait");
          List.iter
            (function
              | Protocol.Question_asked { question; _ } ->
                  let ends = List.length (List.filter (fun body -> ended question [ body ]) all) in
                  if ends <> 1 then Test.fail_reportf "a turn ended %d times" ends
              | _ -> ())
            all;
          ignore
            (List.fold_left
               (fun past body ->
                 (match body with Protocol.Question_asked _ when under_way (List.rev past) <> [] -> Test.fail_report "two turns of a chat run at once" | _ -> ());
                 body :: past)
               [] all);
          List.iter
            (fun (text, went) ->
              let times = List.length (List.filter (fun (message : Lanes.Catchup.message) -> String.equal message.words text) spoken) in
              let refused = went = Refused || List.mem text failed in
              match (refused, times) with
              | true, 0 | false, 1 -> ()
              | _ -> Test.fail_reportf "%S is in the chat %d times" text times)
            sent;
          let lined =
            List.filter_map (fun (at, step) -> match step with Write (After, takes) when not (List.mem (words (at + 1) takes) failed) -> Some (words (at + 1) takes) | _ -> None) (List.mapi (fun at step -> (at, step)) steps)
          in
          if List.filter (fun said -> List.mem said lined) (List.map (fun (message : Lanes.Catchup.message) -> message.words) spoken) <> lined then
            Test.fail_report "words queued earlier went later";
          if reached = [] && List.exists (function Protocol.Question_answered _ -> true | _ -> false) all then Test.fail_report "an answer to words the program never got";
          List.length (List.sort_uniq String.compare reached) = List.length reached || Test.fail_reportf "the program got the same words twice: %s" (String.concat " " reached));
    ]
