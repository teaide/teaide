type t =
  | View [@name "view"]
  | Comment [@name "comment"]
  | Ask [@name "ask"]
  | Start_goal [@name "start_goal"]
  | Steer [@name "steer"]
  | Rule [@name "rule"]
  | Answer_consent [@name "answer_consent"]
  | Invite [@name "invite"]
[@@deriving json] [@@compact_variants]

let all = [ View; Comment; Ask; Start_goal; Steer; Rule; Answer_consent; Invite ]

let to_string value = Derived.Word.said to_json value

let least : t -> Role.t = function
  | View | Comment -> Guest
  | Ask -> Member
  | Start_goal | Steer -> Builder
  | Rule | Answer_consent | Invite -> Approver

let held role = List.filter (fun right -> Role.rank (least right) <= Role.rank role) all

let needed : Protocol.command -> t = function
  | Source_watch { sources } ->
      Option.fold ~none:View
        ~some:(fun _ -> Steer)
        (List.find_opt (fun source -> List.exists (fun prefix -> String.starts_with ~prefix source) [ "mcp:node/"; "mcp:terminal/" ]) sources)
  | Log_since _ | Display_attach _ | Display_acks _ | Surface_visibility _ | File_list _ | File_open _ | Editor_focused _ | Ref_focused _
  | Auto_view _ | Layout_attach _ | Layout_commit _ | Layout_save _ | Widget_event _ | Widget_pointer _ | Device_pair _ | Device_revoke _ | Device_decline _ | Device_asks | Wifi_set _ | Push_subscribe _
  | Push_unsubscribe _ | Push_test _ | Cloud_sign_in _ | Cloud_sign_in_stop | Cloud_sign_in_reopen | Cloud_sign_out | Cloud_revoke _ | Cloud_company _ | Github_connect _ | Integration_secret _ | Evidence_export _ | Model_settings _ | Model_configure _ | Chat_model _ | Dictation_configure _ | Chat_present _
  | Presence_read | Question_look _ | Person_active | Queue_list _ | Spend_read _ | Plan_read _ | Browser_look _ | Browser_hover _ | Browser_pick _ | Browser_copy { take = Take_copy } | Browser_logs | Browser_pins ->
      View
  | Comment_on_file _ | Comment_on_widget _ | Comment_on_node _ | Comment_reply _ | Thread_resolve _ | Presence_typing _ -> Comment
  | Conversation_ask _ | Conversation_reply _ | Conversation_fork _ | Conversation_set _ | Dictation_prepare | Dictation_audio _ -> Ask
  | Input_submit _ | Groom_step _ | Chat_say _ | Chat_start _ | Chat_new _ | Chat_relay _ | Chat_action _ | File_save _ | Widget_create _ | Widget_create_from_bus _ | Goal_continue _
  | Queue_raise _ | Queue_send _ | Queue_remove _ | Browser_pin _ | Browser_resolve _ ->
      Start_goal
  | Room_bring _ | Room_offers _ | Room_agent_pause _ | Room_agent_remove _ | Room_owner_answer _ | Decision_answer _ | Widget_undo _ | Widget_drop _ | Widget_restore _ | Integration_use _ | Goal_stop _ | Question_stop { keep = None; _ } | Question_skip _ | Agent_stop _ | Agent_retry _ | Tool_call _ | Merge_resolve _ | File_external _ | Chat_place _ | Worktree_retire _ | Chat_opener _
  | Plan_write _ | Plan_retitle _ | Plan_give _ | Browser_fit _ | Browser_open _ | Browser_input _ | Browser_go _ | Browser_copy { take = Take_cut } | Browser_hand_back | Browser_forget _ ->
      Steer
  | Chat_open _ -> View
  | Room_agents_rule _ | Diff_accept _ | Diff_return _ | Diff_reject _ | Diff_file_rule _ | Chat_edits_choose _ | Review_remark _ | Review_drop _ | Review_send _ | Layer_accept _ | Layer_decline _ | Access_answer _ | Pull_rule _ -> Rule
  | Question_stop { keep = Some _; _ } | Consent_answer _ | Consent_revoke _ | Trust_grant _ | Trust_review _ | Run_answer _ | Capability_answer _ | Chat_access_remove _ | Bar_place _ -> Answer_consent
  | Person_invite _ | Invite_revoke _ -> Invite
