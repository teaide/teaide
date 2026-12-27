open Jsonkit.Primitives

module Wire = struct
  type request = { goal : string option; [@option] thread : string option; [@option] path : string option [@option] } [@@deriving of_json]

  module Read = struct
    open Derived.Lenient

    type chats = { chats : Derived.Foreign.t list option [@option] } [@@deriving of_json]
    type projects = {
      projects : Derived.Foreign.t list option; [@option]
      this : string option; [@option]
      home : Derived.Foreign.t; [@default Derived.Foreign.of_json (`String "")]
    }
    [@@deriving of_json]
  end

  type chats = { chats : Derived.Foreign.t list } [@@deriving to_json]
  type projects = { projects : Derived.Foreign.t list; this : string; home : Derived.Foreign.t } [@@deriving to_json]
end

type call = Chat_list | Chat_projects | Chat_thread | Chat_changes | Chat_tree | Chat_file of Sight.Touched.t | Chat_search | Room_act

let beyond beyond = Protocol.Outside_chat { beyond }

let file held path = Option.to_result ~none:(beyond (Beyond_file { path })) (Sight.touched held path)

let room_file held name =
  match (String.index_opt name ':', String.rindex_opt name '@') with
  | Some colon, Some at when String.sub name 0 colon = "file" && at > colon + 1 -> file held (String.sub name (colon + 1) (at - colon - 1))
  | Some _, (Some _ | None) | None, (Some _ | None) -> Error (beyond (Beyond_kind { kind = name }))

let call held ~integration ~tool arguments =
  let given = Option.value ~default:{ Wire.goal = None; thread = None; path = None } (Result.to_option (Derived.read Wire.request_of_json arguments)) in
  let session =
    match (given.goal, given.thread) with
    | Some goal, _ -> Some (Protocol.Goal_session { goal = Goal_id goal })
    | None, Some thread -> Some (Protocol.Thread_session { conversation = Conversation_id thread })
    | None, None -> None
  in
  let ours read = if session = Some (Room.session (Sight.room held)) then Ok read else Error (beyond Beyond_other_chat) in
  match (integration, tool) with
  | "agents", ("window" | "chats") -> Ok Chat_list
  | "agents", "projects" -> Ok Chat_projects
  | "agents", "chat" -> ours Chat_thread
  | "agents", "changes" -> ours Chat_changes
  | "agents", "chat_tree" -> ours Chat_tree
  | "agents", "chat_search" -> ours Chat_search
  | "agents", "chat_file" ->
      Result.bind (ours ()) (fun () -> Result.map (fun touched -> Chat_file touched) (file held (Option.value ~default:"" given.path)))
  | "room", ("plan" | "retitle" | "give" | "roles" | "narrow") -> ours Room_act
  | ("terminal" | "node"), _ -> Error (beyond Beyond_terminal)
  | _ -> Error (beyond (Beyond_kind { kind = integration ^ "." ^ tool }))

let source held source =
  let refused = Error (beyond (Beyond_kind { kind = source })) in
  match (String.starts_with ~prefix:"mcp:" source, String.index_opt source '/', String.index_opt source '?') with
  | true, Some slash, Some question when slash < question -> (
      match Yojson.Safe.from_string (String.sub source (question + 1) (String.length source - question - 1)) with
      | arguments -> call held ~integration:(String.sub source 4 (slash - 4)) ~tool:(String.sub source (slash + 1) (question - slash - 1)) arguments
      | exception Yojson.Json_error _ -> refused)
  | (true | false), (Some _ | None), (Some _ | None) -> refused

let narrowed held call json =
  let room = Sight.room held in
  match call with
  | Chat_list ->
      let chats =
        match Derived.read Wire.Read.chats_of_json json with
        | Error _ -> []
        | Ok { chats } ->
            List.filter
              (fun value ->
                match Protocol.chat_row_parsed (Derived.Foreign.given value) with
                | Ok row -> (
                    row.session = Room.session room
                    && match (Room.project room, row.place) with Some project, Some place -> place.project = project | (Some _ | None), (Some _ | None) -> true)
                | Error _ -> false)
              (Option.value ~default:[] chats)
      in
      (Wire.chats_to_json { chats } :> Yojson.Safe.t)
  | Chat_projects ->
      let provided =
        Option.value ~default:{ Wire.Read.projects = None; this = None; home = Derived.Foreign.of_json (`String "") }
          (Result.to_option (Derived.read Wire.Read.projects_of_json json))
      in
      let key = Option.value ~default:(Option.value ~default:"" provided.this) (Room.project room) in
      let projects =
        List.filter
          (fun project ->
            Result.fold ~ok:(fun (project : Protocol.chat_project) -> project.key = key) ~error:(fun _ -> false)
              (Protocol.chat_project_parsed (Derived.Foreign.given project)))
          (Option.value ~default:[] provided.projects)
      in
      (Wire.projects_to_json { projects; this = key; home = provided.home } :> Yojson.Safe.t)
  | Chat_tree ->
      Result.fold ~error:(fun _ -> (Protocol.chat_tree_to_json { entries = []; more = 0 } :> Yojson.Safe.t))
        ~ok:(fun (tree : Protocol.chat_tree) ->
          let files = List.map Sight.Touched.path (Sight.files held) in
          let touched (entry : Protocol.chat_tree_entry) =
            match entry.kind with
            | Tree_file -> List.mem entry.path files
            | Tree_folder -> List.exists (String.starts_with ~prefix:(entry.path ^ "/")) files
          in
          (Protocol.chat_tree_to_json { entries = List.filter touched tree.entries; more = 0 } :> Yojson.Safe.t))
        (Protocol.chat_tree_parsed json)
  | Chat_search ->
      Result.fold ~error:(fun _ -> (Protocol.chat_hits_to_json { hits = []; more = 0 } :> Yojson.Safe.t))
        ~ok:(fun (hits : Protocol.chat_hits) ->
          let touched (hit : Protocol.chat_hit) = Option.map (fun _ -> hit) (Sight.touched held hit.file) in
          (Protocol.chat_hits_to_json { hits = List.filter_map touched hits.hits; more = 0 } :> Yojson.Safe.t))
        (Protocol.chat_hits_parsed json)
  | Chat_thread ->
      Result.fold ~error:(fun _ -> Derived.no_fields)
        ~ok:(fun (thread : Protocol.chat_thread) -> (Protocol.chat_thread_to_json { thread with consent = None; preview = None } :> Yojson.Safe.t))
        (Protocol.chat_thread_parsed json)
  | Chat_changes ->
      Result.fold ~error:(fun _ -> Derived.no_fields)
        ~ok:(fun (changes : Protocol.chat_changes) ->
          let agents (change : Protocol.chat_change) =
            match change.standing with Change_undecided | Change_accepted | Change_discarded -> true | Change_uncommitted | Change_pulled -> false
          in
          (Protocol.chat_changes_to_json { changes with files = List.filter agents changes.files; pull = None } :> Yojson.Safe.t))
        (Protocol.chat_changes_parsed json)
  | Chat_file _ | Room_act -> json

let command held (command : Protocol.command) =
  let kind () = beyond (Beyond_kind { kind = Protocol.command_kind command }) in
  let within id = Option.to_result ~none:(beyond Beyond_other_chat) (Option.map (fun _ -> command) (Sight.holds held id)) in
  let ours session = if session = Room.session (Sight.room held) then Ok command else Error (beyond Beyond_other_chat) in
  match command with
  | Log_since _ | Display_acks _ | Surface_visibility _ | Layout_attach _ | Layout_commit _ -> Ok command
  | Display_attach { surfaces } -> Ok (Display_attach { surfaces = List.filter_map (fun (shown : Protocol.held) -> Option.map (fun _ -> shown) (Sight.shows held shown.surface)) surfaces })
  | Source_watch { sources } -> Ok (Source_watch { sources = List.filter_map (fun watched -> Result.to_option (Result.map (fun _ -> watched) (source held watched))) sources })
  | Diff_accept { diff } | Diff_return { diff; _ } | Diff_reject { diff } | Diff_file_rule { diff; _ } | Merge_resolve { diff; _ } -> within (Diff diff)
  | Decision_answer { decision; _ } | Run_answer { ask = decision; _ } | Capability_answer { ask = decision; _ } -> within (Decision decision)
  | Goal_stop { goal } | Goal_continue { goal; _ } -> within (Goal goal)
  | Question_stop { question; keep = None } | Question_look { question } | Question_skip { question; _ } -> within (Question question)
  | Question_stop { keep = Some _; _ } -> Error (kind ())
  | Agent_stop { agent } | Agent_retry { agent } -> within (Agent agent)
  | Consent_answer { consent; _ } | Consent_revoke { consent } -> within (Consent consent)
  | Comment_reply { thread; _ } | Thread_resolve { thread } -> within (Thread thread)
  | Comment_on_file { room; _ } -> Result.map (fun _ -> command) (room_file held room)
  | File_open { path } -> Result.map (fun _ -> command) (file held path)
  | Editor_focused { path } -> Option.fold ~none:(Ok command) ~some:(fun path -> Result.map (fun _ -> command) (file held path)) path
  | Chat_say { session = Some session; _ } | Browser_pin { session; _ } -> ours session
  | Browser_resolve { pin } -> within (Pin pin)
  | Browser_look _ | Browser_hover _ | Browser_pick _ | Browser_logs | Browser_pins | Browser_fit _ | Browser_open _ | Browser_input _ | Browser_go _ | Browser_copy _ | Browser_hand_back -> Ok command
  | Person_active -> Ok command
  | Chat_present { session } -> Option.fold ~none:(Ok command) ~some:ours session
  | Groom_step { conversation; _ } | Conversation_reply { conversation; _ } | Room_bring { conversation; _ } | Room_offers { conversation } | Room_agent_pause { conversation; _ } | Room_agent_remove { conversation; _ }
  | Room_owner_answer { conversation; _ }
  | Spend_read { conversation } | Plan_read { conversation } | Plan_write { conversation; _ } | Plan_retitle { conversation; _ } | Plan_give { conversation; _ } ->
      ours (Thread_session { conversation })
  | Queue_list { session } | Queue_raise { session; _ } | Queue_send { session; _ } | Queue_remove { session; _ } -> ours session
  | Presence_read | Presence_typing { state = Typing_stopped } | Device_asks -> Ok command
  | Presence_typing { state = Typing_in { item } } -> Option.to_result ~none:(beyond Beyond_other_chat) (Option.map (fun _ -> command) (Room.names (Sight.room held) item))
  | Tool_call { integration; tool; arguments; _ } -> Result.map (fun _ -> command) (call held ~integration ~tool arguments)
  | File_save { path; _ } | File_external { path } -> Error (beyond (Beyond_file { path }))
  | Input_submit _ | Chat_say { session = None; _ } | Chat_start _ | Chat_new _ | Chat_relay _ | Conversation_ask _ | Conversation_fork _ -> Error (beyond Beyond_other_chat)
  | Widget_event { widget; _ } | Widget_pointer { widget; _ } -> Option.to_result ~none:(beyond Beyond_other_chat) (Option.map (fun _ -> command) (Sight.shows held widget))
  | File_list _ | Widget_create _ | Widget_create_from_bus _ | Comment_on_widget _ | Comment_on_node _ | Person_invite _
  | Invite_revoke _ | Github_connect _ | Integration_secret _ | Integration_use _ | Widget_undo _ | Widget_drop _ | Widget_restore _ | Device_pair _ | Device_revoke _ | Device_decline _ | Wifi_set _
  | Push_subscribe _ | Push_unsubscribe _ | Push_test _ | Cloud_sign_in _ | Cloud_sign_in_stop | Cloud_sign_in_reopen | Cloud_sign_out | Cloud_revoke _ | Cloud_company _ | Auto_view _ | Chat_action _ | Ref_focused _ | Room_agents_rule _
  | Chat_place _ | Chat_edits_choose _ | Review_remark _ | Review_drop _ | Review_send _ | Chat_access_remove _ | Bar_place _ | Chat_opener _ | Chat_open _ | Dictation_prepare | Dictation_configure _ | Dictation_audio _
  | Worktree_retire _ | Model_settings _ | Model_configure _ | Chat_model _ | Conversation_set _ | Layout_save _ | Layer_accept _ | Layer_decline _ | Pull_rule _
  | Access_answer _ | Trust_grant _ | Trust_review _ | Evidence_export _ | Browser_forget _ ->
      Error (kind ())

let reply held ~called (reply : Protocol.reply) =
  let ours session grown = if session = Room.session (Sight.room held) then Some grown else None in
  match reply with
  | Problem _ | Info _ | Tool_refused _ | Person_admitted _ | Member_admitted _ | Model_settings_refused _ | Arrangement_loaded _ | Room_offered _ -> Some reply
  | File_opened ({ path; _ } as opened) -> Option.map (fun _ -> Protocol.File_opened { opened with access = Read_only }) (Sight.touched held path)
  | Editor_open { path; _ } -> Option.map (fun _ -> reply) (Sight.touched held path)
  | Tool_answered { call; result } -> Option.map (fun read -> Protocol.Tool_answered { call; result = narrowed held read result }) (called call)
  | Source_changed { source = watched; value } -> Result.to_option (Result.map (fun read -> Protocol.Source_changed { source = watched; value = narrowed held read value }) (source held watched))
  | Chat_opened { session } | Chat_model_changed { session; _ } -> ours session reply
  | Conversation_recorded { conversation; _ } | Spend_listed { conversation; _ } | Plan_listed { conversation; _ } | Plan_changed { conversation; _ } ->
      ours (Thread_session { conversation }) reply
  | Queue_listed { session; _ } -> ours session reply
  | Question_looked { question; _ } -> Option.map (fun _ -> reply) (Sight.holds held (Question question))
  | Presence_listed { people } ->
      let here item = Option.bind item (fun item -> Option.map (fun _ -> item) (Room.names (Sight.room held) item)) in
      Some
        (Protocol.Presence_listed
           {
             people =
               List.filter_map
                 (fun (person : Protocol.presence_person) -> Option.map (fun item -> { person with item = Some item; typing = here person.typing }) (here person.item))
                 people;
           })
  | Display_frame { surface; _ } -> Option.map (fun _ -> reply) (Sight.shows held surface)
  | Browser_frame frame ->
      Some (Protocol.Browser_frame { frame with marks = List.filter_map (fun (mark : Protocol.browser_mark) -> Option.map (fun _ -> mark) (Sight.holds held (Pin mark.pin))) frame.marks })
  | Browser_hit _ | Browser_picked _ | Browser_copied _ -> Some reply
  | Browser_pinned_all known -> Some (Protocol.Browser_pinned_all { known with pins = List.filter_map (fun (pinned : Protocol.page_pinned) -> ours pinned.pin.session pinned) known.pins })
  | Browser_logged logged -> Some (Protocol.Browser_logged { logged with sites = [] })
  | File_listed _ | Trust_asked _ | Dictation_offered _ | Dictation_heard _ | Invite_minted _ | Pairing_minted _ | Pairing_asks _ | Cloud_signed_in _ | Cloud_signing_in _ | Auto_viewed _
  | Conversation_started _ | Model_settings_read _ | Model_configured _ | Layout_saved _ ->
      None
