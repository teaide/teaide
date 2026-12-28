(* A chat put on another model by its agent, whatever else waits in it: each request goes on at once on each model asked
   for, before the words queued behind it, once on each, and the chat stays on the last one. *)
open QCheck2

type model = One | Two | Three [@@deriving show { with_path = false }]

let code = function One -> "m-one" | Two -> "m-two" | Three -> "m-three"

(** A message: the model its agent asks for in each turn that has it, one a turn. *)
type message = model list [@@deriving show { with_path = false }]

(** The turns a message takes from the model the chat is on, and the one it leaves the chat on. *)
let rec turns ~had on (message : message) =
  match message with
  | wanted :: rest when wanted <> on && not (List.mem wanted had) ->
      let later, last = turns ~had:(on :: had) wanted rest in
      (on :: later, last)
  | _ :: _ | [] -> ([ on ], on)

let () =
  Pbt.run
    [
      Test.make ~name:"a request goes on at once on each model its agent was asked for, once on each, and nothing said is lost" ~count:(Pbt.count 30)
        ~print:Print.(list show_message)
        Gen.(list_size (int_range 1 4) (list_size (int_range 0 4) (oneof_list [ One; Two; Three ])))
        (fun messages ->
          let dir = Chat_world.project () in
          Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "claude", "model": "m-one"}|});
          let { Chat_world.log; converse; author; deliveries; _ } = Chat_world.started dir in
          let words at = Printf.sprintf "word=w%d; does=answers; after=0.060;" at in
          let expected, last =
            List.fold_left
              (fun (heard, on) (at, message) ->
                let taken, on = turns ~had:[] on message in
                (heard @ List.map (fun model -> Printf.sprintf "w%d %s" at (code model)) taken, on))
              ([], One)
              (List.mapi (fun at message -> (at, message)) messages)
          in
          let heard () = try In_channel.with_open_bin (Filename.concat dir "heard_on") In_channel.input_lines with Sys_error _ -> [] in
          let work =
            let open Lwt.Syntax in
            let* _ = Model.offered ~project:dir in
            let* opened = Converse.ask converse ~author ~context:`Null (words 0) in
            let conversation = match opened with Ok posted -> posted.conversation | Error problem -> failwith (Protocol.problem_name problem) in
            let thread = Protocol.Thread_session { conversation } in
            List.iteri (fun at _ -> if at > 0 then Converse.waits converse thread { by = Chat_world.by; message = { text = words at; attachments = [] } }) messages;
            let left = Hashtbl.create 4 and order = ref messages in
            let rec asking seen =
              let next = function Protocol.Question_asked { turn = Some turn; _ } -> Some turn | _ -> None in
              let* seen, turn = Log.awaited log ~from:seen next |> Lwt.map (fun turn -> (Log.last log, turn)) in
              if not (Hashtbl.mem left turn) then (
                Hashtbl.replace left turn (match !order with message :: rest -> order := rest; message | [] -> []));
              let* () =
                match Hashtbl.find left turn with
                | [] -> Lwt.return_unit
                | wanted :: rest ->
                    Hashtbl.replace left turn rest;
                    Lwt.map ignore (Converse.switched converse ~owner:author { thread = conversation; turn; model = code wanted })
              in
              asking seen
            in
            let asks = asking 0 and loop = Converse.Deliveries.run deliveries in
            let rec all_heard () = if List.length (heard ()) >= List.length expected then Lwt.return_unit else Lwt.bind (Duration.sleep (Duration.of_ms 20)) all_heard in
            let* () = Duration.timeout (Duration.of_seconds 8.) ~late:() (all_heard ()) in
            let+ () = Duration.sleep (Duration.of_ms 200) in
            Lwt.cancel asks;
            Lwt.cancel loop;
            Model.current ~project:dir thread
          in
          let on = Lwt_main.run work in
          if heard () <> expected then Test.fail_reportf "heard %s\nnot   %s" (String.concat ", " (heard ())) (String.concat ", " expected);
          match on with
          | Some (Claude_model { model }) -> String.equal model (code last) || Test.fail_reportf "left on %s, not %s" model (code last)
          | Some _ | None -> Test.fail_report "the chat is on no model");
      Test.make ~name:"words written at any moment of a switch lose neither themselves nor the request that moves" ~count:(Pbt.count 40)
        ~print:Print.(pair int (list int))
        Gen.(pair (int_range 0 40) (list_size (int_range 1 3) (int_range 0 200)))
        (fun (lasts, moments) ->
          let dir = Chat_world.project () in
          Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "claude", "model": "m-one"}|});
          let { Chat_world.converse; author; deliveries; _ } = Chat_world.started dir in
          let words at = Printf.sprintf "word=w%d; does=answers; after=%.3f;" at (Duration.to_seconds (Duration.of_ms lasts)) in
          let heard () = try In_channel.with_open_bin (Filename.concat dir "heard_on") In_channel.input_lines with Sys_error _ -> [] in
          let work =
            let open Lwt.Syntax in
            let* _ = Model.offered ~project:dir in
            let* opened = Converse.ask converse ~author ~context:`Null (words 0) in
            let conversation, turn = match opened with Ok posted -> (posted.conversation, posted.turn) | Error problem -> failwith (Protocol.problem_name problem) in
            let* switched = Converse.switched converse ~owner:author { thread = conversation; turn; model = "m-two" } in
            let loop = Converse.Deliveries.run deliveries in
            let* sent =
              Lwt_list.mapi_p
                (fun at moment ->
                  let* () = Duration.sleep (Duration.of_ms moment) in
                  Lwt.map (Result.map ignore) (Converse.sent converse ~author ~by:Chat_world.by ~attachments:[] ~context:`Null ~delivery:None conversation (words (at + 1))))
                moments
            in
            let rec quiet () =
              match Converse.chat_state converse (Thread_session { conversation }) with
              | Some (Chat_done | Chat_failed | Chat_idle) -> Lwt.return_unit
              | Some _ | None -> Lwt.bind (Duration.sleep (Duration.of_ms 20)) quiet
            in
            let* () = Duration.sleep (Duration.of_ms 150) in
            let* () = Duration.timeout (Duration.of_seconds 6.) ~late:() (quiet ()) in
            let+ () = Duration.sleep (Duration.of_ms 250) in
            Lwt.cancel loop;
            (switched, sent)
          in
          let switched, sent = Lwt_main.run work in
          let times line = List.length (List.filter (String.starts_with ~prefix:line) (heard ())) in
          let told = String.concat ", " (heard ()) in
          (match switched with Ok (Agents.Switched_to _) -> () | Ok (Already_on _) | Error _ -> Test.fail_report "the chat did not take the other model");
          if times "w0 m-two" <> 1 then Test.fail_reportf "the request went on %d times on the other model: %s" (times "w0 m-two") told;
          List.iteri
            (fun at went ->
              let word = Printf.sprintf "w%d " (at + 1) in
              match went with
              | Ok () when times word <> 1 -> Test.fail_reportf "%swas taken and reached a model %d times: %s" word (times word) told
              | Ok () | Error _ -> ())
            sent;
          true);
    ]
