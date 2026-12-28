open QCheck2

let credited =
  let people : Protocol.steerer list = [ { person = "max"; name = "Max" }; { person = "asya"; name = "Asya" }; { person = "bo"; name = "Bo" } ] in
  let unrouted ~reply:_ = Lwt.return_unit in
  let elsewhere =
    {
      Commands.widget_event = (fun ~by:_ ~runs:_ ~widget:_ ~version:_ ~path:_ ~text:_ -> unrouted);
      widget_pointer = (fun ~by:_ ~runs:_ ~widget:_ ~version:_ ~path:_ ~pointer:_ -> unrouted);
      tool_call = (fun ~call:_ ~integration:_ ~tool:_ ~arguments:_ -> unrouted);
      input_submit = (fun ~by:_ ~text:_ -> unrouted);
      browser = (fun ~by:_ _ -> unrouted);
      chat_say = (fun ~by:_ ~text:_ ~attachments:_ ~session:_ ~delivery:_ ~addressed:_ ~groom_with:_ -> unrouted);
      chat_start = (fun ~by:_ ~conversation:_ ~text:_ -> unrouted);
      groom_step = (fun ~by:_ ~conversation:_ ~groom:_ _ -> unrouted);
      chat_action = (fun ~action:_ -> unrouted);
      chat_new = (fun ~by:_ ~text:_ ~place:_ ~attachments:_ ~waiting:_ ~groom_with:_ -> unrouted);
      chat_place = (fun ~session:_ ~change:_ -> unrouted);
      chat_delete = (fun ~conversation:_ -> unrouted);
      chat_edits = (fun ~session:_ ~choice:_ -> unrouted);
      review_remark = (fun ~session:_ ~remark:_ ~path:_ ~line:_ ~text:_ -> unrouted);
      review_drop = (fun ~session:_ ~remark:_ -> unrouted);
      review_send = (fun ~session:_ ~answer:_ ~words:_ -> unrouted);
      worktree_retire = (fun ~path:_ ~work:_ -> unrouted);
      widget_create = (fun ~name:_ ~integration:_ ~tool:_ ~arguments:_ -> unrouted);
      widget_create_from_bus = (fun ~name:_ ~source:_ -> unrouted);
      auto_view = (fun ~call:_ ~value:_ -> unrouted);
      goal_stop = (fun ~goal:_ -> unrouted);
      question_stop = (fun ~question:_ ~keep:_ -> unrouted);
      question_look = (fun ~question:_ -> unrouted);
      question_skip = (fun ~question:_ ~command:_ -> unrouted);
      goal_continue = (fun ~goal:_ ~budget:_ -> unrouted);
      agent_stop = (fun ~agent:_ -> unrouted);
      agent_retry = (fun ~agent:_ -> unrouted);
      editor_focused = (fun ~path:_ -> Lwt.return_unit);
      ref_focused = (fun ~ref:_ -> Lwt.return_unit);
      evidence_export = (fun ~scope:_ ~reply:_ -> Lwt.return_unit);
      widget_undo = (fun ~question:_ ~widget:_ -> unrouted);
      widget_drop = (fun ~widget:_ -> Lwt.return_unit);
      widget_restore = (fun ~widget:_ -> unrouted);
      person_active = (fun () -> Lwt.return_unit);
      chat_present = (fun ~session:_ -> Lwt.return_unit);
      chat_open = (fun ~widget:_ ~subject:_ -> Lwt.return_unit);
      room_rule = (fun ~by:_ ~conversation:_ _ -> unrouted);
      room_pause = (fun ~by:_ ~conversation:_ ~agent:_ _ -> unrouted);
      room_remove = (fun ~by:_ ~conversation:_ ~agent:_ -> unrouted);
      room_bring = (fun ~by:_ ~conversation:_ _ _ -> unrouted);
      room_offers = (fun ~by:_ ~conversation:_ -> unrouted);
      room_owner_answer = (fun ~by:_ ~conversation:_ ~agent:_ ~ask:_ _ -> unrouted);
      queue = (fun ~by:_ ~session:_ _ -> unrouted);
      plan = (fun ~by:_ ~conversation:_ _ -> unrouted);
    }
  in
  Test.make ~name:"an answer to an agent's question is credited to the person who sent it, in the log and in the chat on every screen; a stopped agent takes none"
    ~count:(Pbt.count 60)
    Gen.(triple (int_range 1 3) (list_size (int_range 0 2) (int_range 0 2)) (list_size (int_range 1 8) (triple (int_range 0 2) (oneof_list people) (oneof_list [ "In memory"; "On disk"; "Keep" ]))))
    (fun (asked, stopped, answers) ->
      let project = Filename.temp_dir "teaide-pbt-answers" "" in
      Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote project))) (fun () ->
          match Log.open_ ~dir:project with
          | Error _ -> false
          | Ok log ->
              let session = Protocol.Session_id "s" and words = "Cache parsed modules" in
              let goal n = Protocol.Goal_id (Printf.sprintf "g%d" n) and agent n = Protocol.Agent_id (Printf.sprintf "a%d" n) in
              let decision n = Protocol.Decision_id (Printf.sprintf "d%d" n) in
              List.iter
                (fun n ->
                  List.iter
                    (fun body -> ignore (Log.append log ~session body))
                    [
                      Protocol.Goal_created { goal = goal n; text = words };
                      Agent_spawned { agent = agent n; goal = goal n; parent = None; task = "t"; title = None; role = None };
                      Decision_asked { decision = decision n; agent = agent n; question = "Keep the module cache in memory or on disk?"; options = []; elsewhere = None; command = None };
                    ])
                (List.init asked Fun.id);
              let stopped = List.filter (fun n -> n < asked) stopped in
              List.iter (fun n -> ignore (Log.append log ~session (Agent_stopped { agent = agent n; cause = Person_stopped }))) stopped;
              let kernel = Commands.create log (Workspace.at project) ~toolchain:(Toolchain.inherited ()) ~session in
              List.iter
                (fun (n, by, choice) ->
                  Lwt_main.run
                    (Commands.handle kernel elsewhere ~by ~runs:(fun _ -> Lwt.return_error Protocol.Owner_only) ~reply:(fun _ -> Lwt.return_unit)
                       (Decision_answer { decision = decision (n mod asked); choice })))
                answers;
              let events = Log.since log 0 in
              let chats = Chats.of_events events [] in
              List.for_all
                (fun n ->
                  let first = List.find_opt (fun (m, _, _) -> m mod asked = n && not (List.mem n stopped)) answers in
                  let logged =
                    List.filter_map
                      (fun (event : Protocol.event) ->
                        match event.body with Decision_answered answered when answered.decision = decision n -> Some (answered.choice, answered.by) | _ -> None)
                      events
                  in
                  let said =
                    Option.fold ~none:[]
                      ~some:(fun (shown : Protocol.chat_thread) ->
                        List.filter_map (function Protocol.Chat_said { text; by; _ } when text <> words -> Some (text, by) | _ -> None) shown.entries)
                      (Chats.shown chats (Goal_session { goal = goal n }))
                  in
                  let expected = Option.fold ~none:[] ~some:(fun (_, (by : Protocol.steerer), choice) -> [ (choice, Some by) ]) first in
                  logged = expected && said = expected)
                (List.init asked Fun.id)))

let () = Pbt.run [ credited ]
