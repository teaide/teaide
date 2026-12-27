type t = { log : Log.t; workspace : Workspace.t; toolchain : Toolchain.t; session : Protocol.session_id }

(** What a person does to a chat's queue (board L): read it, move a message up one place, send it now, or take it out. *)
type queue_act = Listed | Raised of int | Sent of int | Removed of int

(** What a person does to a room's plan: read it, write a task, retitle one, or give one to an agent by the lease seen. *)
type plan_act = Read | Written of string | Retitled of { task : int; title : string } | Given of { task : int; agent : string; lease : int option }

type elsewhere = {
  widget_event :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    widget:Protocol.widget_id ->
    version:int option ->
    path:Yojson.Safe.t ->
    text:string option ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  widget_pointer :
    by:Protocol.steerer ->
    runs:(Protocol.command -> (Protocol.reply list, Protocol.problem) result Lwt.t) ->
    widget:Protocol.widget_id ->
    version:int option ->
    path:Yojson.Safe.t ->
    pointer:Protocol.pointer ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  tool_call :
    call:string ->
    integration:string ->
    tool:string ->
    arguments:Yojson.Safe.t ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  browser : by:Protocol.steerer -> Protocol.command -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  input_submit : by:Protocol.steerer -> text:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_say :
    by:Protocol.steerer ->
    text:string ->
    attachments:Protocol.chat_upload list ->
    session:Protocol.session_ref option ->
    delivery:Protocol.chat_delivery option ->
    addressed:string option -> groom_with:Protocol.configured_model option ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  groom_step : by:Protocol.steerer -> conversation:Protocol.conversation_id -> groom:Protocol.groom_id -> Protocol.groom_step -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_start : by:Protocol.steerer -> conversation:Protocol.conversation_id -> text:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_action : action:Protocol.provider_action -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_new :
    by:Protocol.steerer ->
    text:string ->
    place:Protocol.new_chat_place ->
    attachments:Protocol.chat_upload list ->
    waiting:string option -> groom_with:Protocol.configured_model option ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  chat_place : session:Protocol.session_ref -> change:Protocol.place_change -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_delete : conversation:Protocol.conversation_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  review_remark :
    session:Protocol.session_ref ->
    remark:Protocol.remark_id option ->
    path:string ->
    line:Protocol.pull_line ->
    text:string ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  review_drop : session:Protocol.session_ref -> remark:Protocol.remark_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  review_send : session:Protocol.session_ref -> answer:Protocol.review_answer -> words:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  chat_edits : session:Protocol.session_ref -> choice:Protocol.edits_choice -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  worktree_retire : path:string -> work:Protocol.worktree_work -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  widget_create :
    name:string option ->
    integration:string ->
    tool:string ->
    arguments:Yojson.Safe.t ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  widget_create_from_bus : name:string option -> source:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  auto_view : call:string -> value:Yojson.Safe.t -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  goal_stop : goal:Protocol.goal_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_stop : question:Protocol.question_id -> keep:Protocol.widget_revision option -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_look : question:Protocol.question_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  question_skip : question:Protocol.question_id -> command:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  goal_continue : goal:Protocol.goal_id -> budget:int -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  agent_stop : agent:Protocol.agent_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  agent_retry : agent:Protocol.agent_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  editor_focused : path:string option -> unit Lwt.t;
  ref_focused : ref:string option -> unit Lwt.t;
  chat_present : session:Protocol.session_ref option -> unit Lwt.t;
  person_active : unit -> unit Lwt.t;
  chat_open : widget:Protocol.widget_id -> subject:Protocol.chat_subject -> unit Lwt.t;
  evidence_export : scope:Protocol.evidence_scope -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  widget_undo : question:Protocol.question_id -> widget:Protocol.widget_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  widget_drop : widget:Protocol.widget_id -> unit Lwt.t;
  widget_restore : widget:Protocol.widget_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_rule : by:Protocol.steerer -> conversation:Protocol.conversation_id -> Protocol.room_agents -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_pause :
    by:Protocol.steerer -> conversation:Protocol.conversation_id -> agent:string -> Protocol.brought_state -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_remove : by:Protocol.steerer -> conversation:Protocol.conversation_id -> agent:string -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_offers : by:Protocol.steerer -> conversation:Protocol.conversation_id -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  room_bring :
    by:Protocol.steerer ->
    conversation:Protocol.conversation_id ->
    Protocol.brought_runtime ->
    Protocol.brought_terms ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
  room_owner_answer :
    by:Protocol.steerer ->
    conversation:Protocol.conversation_id ->
    agent:string ->
    ask:int ->
    Protocol.owner_answer ->
    reply:(Protocol.reply -> unit Lwt.t) ->
    unit Lwt.t;
      (** A brought agent's owner answers what it asks her from her page, as her terminal could. *)
  queue : by:Protocol.steerer -> session:Protocol.session_ref -> queue_act -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
  plan : by:Protocol.steerer -> conversation:Protocol.conversation_id -> plan_act -> reply:(Protocol.reply -> unit Lwt.t) -> unit Lwt.t;
}

(** Why an asked thing cannot be acted on. *)
type closed = Settled | Missing

(** Where an asked thing stands in the log. *)
type 'a pending = Open of 'a | Closed of closed

let create log workspace ~toolchain ~session = { log; workspace; toolchain; session }

let handle t elsewhere ~by ~runs ~reply (command : Protocol.command) =
  let problem problem = reply (Protocol.Problem { problem }) in
  let pending opens settles =
    List.fold_left
      (fun state (event : Protocol.event) ->
        match (opens event.body, settles event.body) with
        | Some opened, _ -> Open opened
        | None, `Settles -> Closed Settled
        | None, `Other -> state)
      (Closed Missing) (Log.since t.log 0)
  in
  let diff_state diff =
    pending
      (function Protocol.Diff_staged staged when staged.diff = diff -> Some (staged.author, staged.hunks) | _ -> None)
      (function
        | Protocol.Diff_accepted settled when settled.diff = diff -> `Settles
        | Protocol.Diff_returned settled when settled.diff = diff -> `Settles
        | Protocol.Diff_rejected settled when settled.diff = diff -> `Settles
        | _ -> `Other)
  in
  let written diff =
    List.find_map (fun (event : Protocol.event) -> match event.body with Diff_applied { diff = applied; checkout; _ } when applied = diff -> Some checkout | _ -> None) (Log.since t.log 0)
  in
  let diff_closed diff = function
    | Settled -> problem (Diff_settled { diff })
    | Missing -> problem (Diff_not_found { diff })
  in
  let append body =
    ignore (Log.append t.log ~session:t.session body);
    Lwt.return_unit
  in
  let readable hunks =
    List.map
      (fun (hunk : Protocol.hunk) ->
        Result.bind
          (Result.map_error (fun (`Path _) -> hunk.file) (Workspace.Path.parse t.workspace hunk.file))
          (fun path ->
            match Workspace.read path with
            | Workspace.Text { text; _ } when text = hunk.before -> Ok (path, hunk.after)
            | _ -> Error hunk.file))
      hunks
  in
  let outdated hunks = List.find_map (function Error file -> Some file | Ok _ -> None) (readable hunks) in
  let kept discarded hunks = List.filter (fun (hunk : Protocol.hunk) -> not (List.mem hunk.file discarded)) hunks in
  let accepted diff (author : Protocol.author) hunks discarded =
    match author with
    | By_agent _ | By_widget _ | By_question _ -> append (Diff_accepted { diff })
    | By_person -> (
        match outdated (kept discarded hunks) with
        | Some file -> problem (Diff_outdated { diff; path = file })
        | None ->
            List.iter (function Ok (path, text) -> Workspace.write path text | Error _ -> ()) (readable (kept discarded hunks));
            append (Diff_accepted { diff }))
  in
  let path text found =
    match Workspace.Path.parse t.workspace text with
    | Ok path -> found path
    | Error (`Path Workspace.Path.Outside) -> problem (Path_outside { path = text })
    | Error (`Path Workspace.Path.Missing) -> problem (File_missing { path = text })
  in
  let text_of path found =
    match Workspace.read path with
    | Workspace.Text { text; version } -> found text version
    | Workspace.Binary -> problem (File_binary { path = Workspace.Path.relative path })
    | Workspace.Too_large size -> problem (File_too_large { path = Workspace.Path.relative path; size })
  in
  match command with
  | Log_since _ | Source_watch _ | Display_attach _ | Display_acks _ | Surface_visibility _ | Layout_attach _ | Layout_commit _ | Layout_save _ | Layer_accept _ | Layer_decline _ | Access_answer _ | Pull_rule _ | Github_connect _ | Integration_secret _ | Integration_use _ | Trust_grant _ | Trust_review _ | Model_settings _ | Model_configure _ | Chat_model _ | Chat_relay _ | Dictation_prepare | Dictation_configure _ | Dictation_audio _ ->
      Lwt.return_unit
  | Widget_event { widget; version; path; text } ->
      Lwt.async (fun () -> Lwt.catch (fun () -> elsewhere.widget_event ~by ~runs ~widget ~version ~path ~text ~reply) (fun _ -> Lwt.return_unit));
      Lwt.return_unit
  | Widget_pointer { widget; version; path; pointer } ->
      Lwt.async (fun () -> Lwt.catch (fun () -> elsewhere.widget_pointer ~by ~runs ~widget ~version ~path ~pointer ~reply) (fun _ -> Lwt.return_unit));
      Lwt.return_unit
  | Tool_call { call; integration; tool; arguments } ->
      Lwt.async (fun () -> Lwt.catch (fun () -> elsewhere.tool_call ~call ~integration ~tool ~arguments ~reply) (fun _ -> Lwt.return_unit));
      Lwt.return_unit
  | Browser_look _ | Browser_fit _ | Browser_open _ | Browser_input _ | Browser_go _ | Browser_copy _ | Browser_hand_back | Browser_hover _ | Browser_pick _ | Browser_pin _ | Browser_resolve _ | Browser_logs | Browser_pins
  | Browser_forget _ ->
      elsewhere.browser ~by command ~reply
  | Input_submit { text } -> elsewhere.input_submit ~by ~text ~reply
  | Groom_step { conversation; groom; step } -> elsewhere.groom_step ~by ~conversation ~groom step ~reply
  | Chat_say { text; session; delivery; attachments; addressed; groom_with } ->
      elsewhere.chat_say ~by ~text ~attachments:(Option.value ~default:[] attachments) ~session ~delivery ~addressed ~groom_with ~reply
  | Chat_start { conversation; text } -> elsewhere.chat_start ~by ~conversation ~text ~reply
  | Room_agents_rule { conversation; agents } -> elsewhere.room_rule ~by ~conversation agents ~reply
  | Room_agent_pause { conversation; agent; state } -> elsewhere.room_pause ~by ~conversation ~agent state ~reply
  | Room_agent_remove { conversation; agent } -> elsewhere.room_remove ~by ~conversation ~agent ~reply
  | Room_bring { conversation; runtime; terms } -> elsewhere.room_bring ~by ~conversation runtime terms ~reply
  | Room_owner_answer { conversation; agent; ask; answer } -> elsewhere.room_owner_answer ~by ~conversation ~agent ~ask answer ~reply
  | Room_offers { conversation } -> elsewhere.room_offers ~by ~conversation ~reply
  | Queue_list { session } -> elsewhere.queue ~by ~session Listed ~reply
  | Queue_raise { session; number } -> elsewhere.queue ~by ~session (Raised number) ~reply
  | Queue_send { session; number } -> elsewhere.queue ~by ~session (Sent number) ~reply
  | Queue_remove { session; number } -> elsewhere.queue ~by ~session (Removed number) ~reply
  | Plan_read { conversation } -> elsewhere.plan ~by ~conversation Read ~reply
  | Plan_write { conversation; title } -> elsewhere.plan ~by ~conversation (Written title) ~reply
  | Plan_retitle { conversation; task; title } -> elsewhere.plan ~by ~conversation (Retitled { task; title }) ~reply
  | Plan_give { conversation; task; agent; lease } -> elsewhere.plan ~by ~conversation (Given { task; agent; lease }) ~reply
  | Spend_read { conversation } ->
      reply
        (Spend_listed
           {
             conversation;
             spent =
               List.fold_left
                 (fun (lines : Protocol.spend_line list) (event : Protocol.event) ->
                   match event.body with
                   | Room_spent { conversation = spent; agent; payer; tokens; cost } when spent = conversation ->
                       if List.exists (fun (line : Protocol.spend_line) -> line.payer.person = payer.person && line.agent = agent) lines then
                         List.map
                           (fun (line : Protocol.spend_line) ->
                             if line.payer.person = payer.person && line.agent = agent then
                               {
                                 line with
                                 tokens = line.tokens + tokens;
                                 cost = (match (line.cost, cost) with Some a, Some b -> Some (a +. b) | known, None | None, known -> known);
                               }
                             else line)
                           lines
                       else lines @ [ { payer; agent; tokens; cost } ]
                   | _ -> lines)
                 [] (Log.since t.log 0);
           })
  | Chat_action { action } -> elsewhere.chat_action ~action ~reply
  | Chat_new { text; place; attachments; waiting; groom_with } -> elsewhere.chat_new ~by ~text ~place ~attachments:(Option.value ~default:[] attachments) ~waiting ~groom_with ~reply
  | Chat_place { session; change } -> elsewhere.chat_place ~session ~change ~reply
  | Conversation_set { conversation; setting = Set_deleted } -> elsewhere.chat_delete ~conversation ~reply
  | Chat_edits_choose { session; choice } -> elsewhere.chat_edits ~session ~choice ~reply
  | Review_remark { session; remark; path; line; text } -> elsewhere.review_remark ~session ~remark ~path ~line ~text ~reply
  | Review_drop { session; remark } -> elsewhere.review_drop ~session ~remark ~reply
  | Review_send { session; answer; words } -> elsewhere.review_send ~session ~answer ~words ~reply
  | Worktree_retire { path; work } -> elsewhere.worktree_retire ~path ~work ~reply
  | Editor_focused { path } -> elsewhere.editor_focused ~path
  | Ref_focused { ref } -> elsewhere.ref_focused ~ref
  | Chat_present { session } -> elsewhere.chat_present ~session
  | Chat_open { widget; subject } -> elsewhere.chat_open ~widget ~subject
  | Person_active -> elsewhere.person_active ()
  | Bar_place { app; standing } -> append (Bar_placed { app; standing })
  | Chat_access_remove { app } -> append (Chat_access_removed { app })
  | Chat_opener { subject; widget } -> append (Chat_opener_set { subject; widget })
  | Widget_create { name; integration; tool; arguments } -> elsewhere.widget_create ~name ~integration ~tool ~arguments ~reply
  | Widget_create_from_bus { name; source } -> elsewhere.widget_create_from_bus ~name ~source ~reply
  | Auto_view { call; value } ->
      Lwt.async (fun () -> Lwt.catch (fun () -> elsewhere.auto_view ~call ~value ~reply) (fun _ -> Lwt.return_unit));
      Lwt.return_unit
  | Comment_on_file _ | Comment_on_widget _ | Comment_on_node _ | Comment_reply _ | Thread_resolve _ | Person_invite _ | Conversation_ask _
  | Conversation_reply _ | Conversation_fork _ | Conversation_set _
  | Device_pair _ | Device_revoke _ | Device_decline _ | Device_asks | Wifi_set _ | Push_subscribe _ | Push_unsubscribe _ | Push_test _ | Cloud_sign_in _ | Cloud_sign_in_stop | Cloud_sign_in_reopen | Cloud_sign_out | Cloud_revoke _ | Cloud_company _ | Invite_revoke _
  | Presence_read | Presence_typing _ ->
      problem
        (Wrong_channel
           { kind = Protocol.command_kind command })
  | Diff_accept { diff } -> (
      match diff_state diff with
      | Open (author, hunks) ->
          accepted diff author hunks
            (match
               Staging.Verdicts.outcome
                 (Staging.Verdicts.settle File_accept
                    (Option.value ~default:(Staging.Verdicts.staged hunks) (Staging.Verdicts.of_events diff (Log.since t.log 0))))
             with
            | Accepted { discarded } -> discarded
            | Pending | Rejected -> [])
      | Closed closed -> diff_closed diff closed)
  | Diff_file_rule { diff; file; ruling } -> (
      match diff_state diff with
      | Closed closed -> diff_closed diff closed
      | Open (author, hunks) -> (
          let verdicts diff hunks = Option.value ~default:(Staging.Verdicts.staged hunks) (Staging.Verdicts.of_events diff (Log.since t.log 0)) in
          let settled diff author hunks ruled =
            let outcome = Staging.Verdicts.outcome ruled in
            match
              Option.bind
                (match (author, outcome) with Protocol.By_person, Staging.Verdicts.Accepted { discarded } -> Some (kept discarded hunks) | _ -> None)
                outdated
            with
            | Some path -> problem (Diff_outdated { diff; path })
            | None ->
                Lwt.bind
                  (append (Diff_file_ruled { diff; file; ruling }))
                  (fun () ->
                    match outcome with
                    | Pending -> Lwt.return_unit
                    | Rejected -> append (Diff_rejected { diff })
                    | Accepted { discarded } -> accepted diff author hunks discarded)
          in
          match Staging.Landed.ruled diff ~file ruling (Staging.Landed.of_events (Log.since t.log 0)) with
          | Error `Not_applied -> (
              match Staging.Verdicts.rule ~file ruling (verdicts diff hunks) with
              | Error `Unknown -> problem (Diff_file_unknown { diff; file })
              | Error `Decided -> problem (Diff_file_decided { diff; file })
              | Ok ruled -> settled diff author hunks ruled)
          | Error `Unknown -> problem (Diff_file_unknown { diff; file })
          | Error `Decided -> problem (Diff_file_decided { diff; file })
          | Error `Kept_later -> problem (Discard_outdated { diff; path = file })
          | Ok step ->
              Lwt.bind (Staging.Landed.carried step) (function
                | Error `Moved -> problem (Discard_outdated { diff; path = file })
                | Ok () ->
                    Lwt_list.iter_s
                      (fun diff ->
                        match diff_state diff with
                        | Closed _ -> Lwt.return_unit
                        | Open (author, hunks) ->
                            Result.fold ~ok:(settled diff author hunks) ~error:(fun (`Unknown | `Decided) -> Lwt.return_unit)
                              (Staging.Verdicts.rule ~file ruling (verdicts diff hunks)))
                      (match step with Kept -> [ diff ] | Restored { diffs; _ } -> diffs))))
  | Diff_return { diff; note } -> (
      match (diff_state diff, written diff) with
      | Open _, Some _ -> problem (Diff_on_disk { diff })
      | Open _, None -> append (Diff_returned { diff; note })
      | Closed closed, _ -> diff_closed diff closed)
  | Diff_reject { diff } -> (
      match (diff_state diff, written diff) with
      | Open _, Some _ -> problem (Diff_on_disk { diff })
      | Open _, None -> append (Diff_rejected { diff })
      | Closed closed, _ -> diff_closed diff closed)
  | Decision_answer { decision; choice } -> (
      match
        pending
          (function Protocol.Decision_asked asked when asked.decision = decision -> Some () | _ -> None)
          (function
            | Protocol.Decision_answered answered when answered.decision = decision -> `Settles
            | _ -> `Other)
      with
      | Open () -> append (Decision_answered { decision; choice; by = Some by })
      | Closed Settled -> problem (Decision_settled { decision })
      | Closed Missing -> problem (Decision_not_found { decision }))
  | Run_answer { ask; answer } -> (
      match
        pending
          (function Protocol.Run_asked asked when asked.ask = ask -> Some () | _ -> None)
          (function
            | Protocol.Run_answered answered when answered.ask = ask -> `Settles
            | _ -> `Other)
      with
      | Open () -> append (Run_answered { ask; answer })
      | Closed Settled -> problem (Decision_settled { decision = ask })
      | Closed Missing -> problem (Decision_not_found { decision = ask }))
  | Capability_answer { ask; answer } -> (
      match
        pending
          (function Protocol.Capability_asked asked when asked.ask = ask -> Some () | _ -> None)
          (function
            | Protocol.Capability_answered answered when answered.ask = ask -> `Settles
            | _ -> `Other)
      with
      | Open () -> append (Capability_answered { ask; answer })
      | Closed Settled -> problem (Decision_settled { decision = ask })
      | Closed Missing -> problem (Decision_not_found { decision = ask }))
  | Widget_undo { question; widget } -> elsewhere.widget_undo ~question ~widget ~reply
  | Widget_drop { widget } -> elsewhere.widget_drop ~widget
  | Widget_restore { widget } -> elsewhere.widget_restore ~widget ~reply
  | Goal_stop { goal } -> elsewhere.goal_stop ~goal ~reply
  | Question_stop { question; keep } -> elsewhere.question_stop ~question ~keep ~reply
  | Question_look { question } -> elsewhere.question_look ~question ~reply
  | Question_skip { question; command } -> elsewhere.question_skip ~question ~command ~reply
  | Goal_continue { goal; budget } -> elsewhere.goal_continue ~goal ~budget ~reply
  | Agent_stop { agent } -> elsewhere.agent_stop ~agent ~reply
  | Agent_retry { agent } -> elsewhere.agent_retry ~agent ~reply
  | Evidence_export { scope } -> elsewhere.evidence_export ~scope ~reply
  | Consent_answer { consent; grant } -> (
      match
        ( List.assoc_opt grant [ ("once", Protocol.Once); ("always", Protocol.Always); ("deny", Protocol.Deny) ],
          pending
            (function Protocol.Consent_asked asked when asked.consent = consent -> Some () | _ -> None)
            (function
              | Protocol.Consent_answered answered when answered.consent = consent -> `Settles
              | _ -> `Other) )
      with
      | None, _ -> problem (Command_unreadable { fault = Misshapen { report = Printf.sprintf "unknown grant %S" grant } })
      | Some grant, Open () -> append (Consent_answered { consent; grant; by = Some by })
      | Some _, Closed Settled -> problem (Consent_settled { consent })
      | Some _, Closed Missing -> problem (Consent_not_found { consent }))
  | Consent_revoke { consent } -> (
      match
        pending
          (function Protocol.Consent_answered { consent = answered; grant = Always; _ } when answered = consent -> Some () | _ -> None)
          (function
            | Protocol.Consent_answered { consent = answered; grant = Grant_revoked; _ } when answered = consent -> `Settles
            | _ -> `Other)
      with
      | Open () -> append (Consent_answered { consent; grant = Grant_revoked; by = Some by })
      | Closed Settled -> problem (Consent_settled { consent })
      | Closed Missing -> problem (Consent_not_found { consent }))
  | Merge_resolve { diff; side } -> (
      match
        ( List.assoc_opt side [ ("theirs", Protocol.Theirs); ("ours", Protocol.Ours) ],
          pending
            (function Protocol.Merge_conflicted conflicted when conflicted.diff = diff -> Some () | _ -> None)
            (function
              | Protocol.Merge_resolved resolved when resolved.diff = diff -> `Settles
              | _ -> `Other) )
      with
      | None, _ -> problem (Command_unreadable { fault = Misshapen { report = Printf.sprintf "unknown side %S" side } })
      | Some side, Open () -> append (Merge_resolved { diff; side })
      | Some _, Closed Settled -> problem (Conflict_settled { diff })
      | Some _, Closed Missing -> problem (Conflict_not_found { diff }))
  | File_list { query } -> reply (File_listed { query; paths = Workspace.list t.workspace ~query })
  | File_open { path = text } when not (Filename.is_relative text) -> (
      match Option.map (fun real -> (real, Unix.stat real)) (Toolchain.holds t.toolchain text) with
      | Some (real, { Unix.st_kind = S_REG; st_size; _ }) when st_size <= 2 * 1024 * 1024 -> (
          match In_channel.with_open_bin real In_channel.input_all with
          | contents when String.is_valid_utf_8 contents ->
              reply (File_opened { path = text; text = contents; version = Workspace.version contents; access = Read_only })
          | _ -> problem (File_binary { path = text })
          | exception Sys_error _ -> problem (File_missing { path = text }))
      | Some (_, { Unix.st_kind = S_REG; st_size; _ }) -> problem (File_too_large { path = text; size = st_size })
      | Some _ -> problem (File_missing { path = text })
      | None -> problem (Path_outside { path = text })
      | exception Unix.Unix_error _ -> problem (File_missing { path = text }))
  | File_open { path = text } ->
      path text (fun found ->
          text_of found (fun text version ->
              reply (File_opened { path = Workspace.Path.relative found; text; version; access = Writable })))
  | File_save { path = text; base; text = edited } ->
      path text (fun found ->
          let relative = Workspace.Path.relative found in
          text_of found (fun current version ->
              if version <> base then problem (File_changed { path = relative })
              else if current = edited then problem (No_changes { path = relative })
              else
                let diff = Protocol.Diff_id (Printf.sprintf "h%d" (Log.last t.log + 1)) in
                Lwt.bind
                  (append
                     (Diff_staged
                        {
                          diff;
                          author = By_person;
                          claim = relative;
                          hunks = [ { file = relative; before = current; after = edited } ];
                          unshown = None;
                        }))
                  (fun () -> reply (Info { info = Edit_staged { diff; path = relative } }))))
  | File_external { path = text } ->
      path text (fun found ->
          Workspace.reveal found;
          reply (Info { info = Opened_externally { path = Workspace.Path.relative found } }))
