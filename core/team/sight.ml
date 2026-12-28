type id =
  | Goal of Protocol.goal_id
  | Agent of Protocol.agent_id
  | Diff of Protocol.diff_id
  | Decision of Protocol.decision_id
  | Consent of Protocol.consent_id
  | Question of Protocol.question_id
  | Thread of Protocol.comment_id
  | Interjection of Protocol.interjection_id
  | Shot of Protocol.shot_id
  | Attachment of string
  | Pin of int
  | Widget of Protocol.widget_id

module Touched = struct
  type t = string

  let path t = t
end

type held = { room : Room.t; ids : id list; touched : Touched.t list; title : string option; branch : string option }

(** Whose a widget is: the owner's own sheet (Your devices, People with its fresh link), or one anyone in the project sees. *)
type whose = Owners | Anyones

type reader = Owner | Guest of (Protocol.widget_id -> whose) | Held of held

(** Whether an event reaches a held guest. *)
type reach = In | Out

let hold room =
  { room; ids = (match Room.session room with Goal_session { goal } -> [ Goal goal ] | Thread_session _ -> []); touched = []; title = None; branch = None }

let room held = held.room
let holds held id = List.find_opt (( = ) id) held.ids

let touched held path =
  let plain = if String.starts_with ~prefix:"./" path then String.sub path 2 (String.length path - 2) else path in
  List.find_opt (String.equal plain) held.touched

let files held = held.touched
let title held = held.title
let branch held = held.branch

let desk (Protocol.Widget_id name as widget) = match name with "Home" | "HomeWorkspace" -> Some widget | _ -> None
let shows held widget = Option.fold (desk widget) ~some:Option.some ~none:(Option.map (fun _ -> widget) (holds held (Widget widget)))

let step held (body : Protocol.body) =
  let out = (held, Out) in
  let within ids grown = Option.fold ~none:out ~some:(fun _ -> (grown, In)) (List.find_map (holds held) ids) in
  let adopt ids added = within ids { held with ids = added @ held.ids } in
  let reading paths grown =
    {
      grown with
      touched =
        List.fold_left
          (fun known path ->
            let plain = if String.starts_with ~prefix:"./" path then String.sub path 2 (String.length path - 2) else path in
            Option.fold ~none:(known @ [ plain ]) ~some:(fun _ -> known) (List.find_opt (String.equal plain) known))
          grown.touched paths;
    }
  in
  let acted (action : Protocol.chat_action) =
    match action with
    | Action_read { path; _ } -> [ path ]
    | Action_searched _ | Action_ran _ | Action_looked _ | Action_listed _ | Action_cloned _ | Action_opened _ | Action_worktree_made _ | Action_model_switched _ | Action_called _
    | Action_failed _ | Action_calls_spent _ | Action_kept _ | Action_web_searched _ | Action_web_read _ | Action_browsed _ | Action_served _ | Action_changes_shown | Action_pull_opened _ | Action_review_suggested ->
        []
  in
  let ours session grown = if session = Room.session held.room then (grown, In) else out in
  let attached items =
    List.filter_map
      (fun (item : Protocol.context_item) ->
        match item.source with
        | Of_attachment { file; _ } -> Some (Attachment file)
        | Of_file _ | Of_lines _ | Of_selection _ | Of_symbol _ | Of_terminal _ | Of_output _ | Of_commit _ | Of_diff _ | Of_problem _ | Of_url _ | Of_tool _ | Of_goal _
        | Of_conversation _ ->
            None)
      items
  in
  let asked_by (asker : Protocol.asker) = match asker with For_agent agent -> [ Agent agent ] | For_widget _ | For_review _ | For_teaide -> [] in
  match body with
  | Goal_created { goal; text } -> within [ Goal goal ] { held with title = Some text }
  | Agent_spawned { agent; goal; parent; _ } -> adopt (Goal goal :: Option.fold ~none:[] ~some:(fun parent -> [ Agent parent ]) parent) [ Agent agent ]
  | Agent_step { agent; _ }
  | Agent_message { agent; _ }
  | Agent_finished { agent; _ }
  | Agent_failed { agent; _ }
  | Budget_tick { agent; _ }
  | Agent_ran { agent; _ }
  | Agent_noted { agent; _ }
  | Agent_stopped { agent; _ }
  | Agent_resumed { agent; _ }
  | Agent_thought { agent; _ }
  | Agent_faulted { agent; _ }
  | Agent_ruled { agent; _ }
  | Agent_unresponsive { agent; _ }
  | Agent_responding { agent }
  | Agent_retried { agent; _ } ->
      within [ Agent agent ] held
  | Agent_acted { agent; action } -> within [ Agent agent ] (reading (acted action) held)
  | Agent_touched { agent; read; changed } -> within [ Agent agent ] (reading (read @ changed) held)
  | Diff_staged { diff; author = By_agent agent; hunks; unshown; _ } ->
      within [ Agent agent ]
        (reading
           (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks @ List.map (fun (file : Protocol.unshown_file) -> file.file) (Option.value ~default:[] unshown))
           { held with ids = Diff diff :: held.ids })
  | Diff_staged { diff; author = By_question question; hunks; unshown; _ } ->
      within [ Question question ]
        (reading
           (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks @ List.map (fun (file : Protocol.unshown_file) -> file.file) (Option.value ~default:[] unshown))
           { held with ids = Diff diff :: held.ids })
  | Diff_staged { author = By_person | By_widget _; _ } -> out
  | Diff_accepted { diff } | Diff_returned { diff; _ } | Diff_rejected { diff } | Diff_file_ruled { diff; _ } | Merge_resolved { diff; _ } -> within [ Diff diff ] held
  | Diff_applied { diff; files; _ } -> within [ Diff diff ] (reading (List.map (fun (file : Protocol.applied_file) -> file.file) files) held)
  | Diff_merged { diff; goal; _ } -> within [ Diff diff; Goal goal ] held
  | Merge_conflicted { diff; goal; files } -> within [ Diff diff; Goal goal ] (reading files held)
  | Decision_asked { decision; agent; _ } -> adopt [ Agent agent ] [ Decision decision ]
  | Run_asked { ask; agent; _ } -> adopt [ Agent agent ] [ Decision ask ]
  | Capability_asked { ask; asker = Asked_by_agent { agent }; _ } -> adopt [ Agent agent ] [ Decision ask ]
  | Capability_asked { ask; asker = Asked_by_question { question }; _ } -> adopt [ Question question ] [ Decision ask ]
  | Capability_asked { ask; asker = Asked_by_room { conversation; _ }; _ } -> ours (Protocol.Thread_session { conversation }) { held with ids = Decision ask :: held.ids }
  | Decision_answered { decision; _ } -> within [ Decision decision ] held
  | Run_answered { ask; _ } | Capability_answered { ask; _ } -> within [ Decision ask ] held
  | Consent_asked { consent; asker; _ } -> adopt (asked_by asker) [ Consent consent ]
  | Consent_answered { consent; _ } -> within [ Consent consent ] held
  | Integration_called { asker; _ } -> within (asked_by asker) held
  | Goal_contexted { goal; items } -> within [ Goal goal ] { held with ids = attached items @ held.ids }
  | Question_asked { question; conversation; items; text; _ } -> (
      match (Room.session held.room, conversation) with
      | Thread_session { conversation = room }, Some asked when room = asked ->
          ({ held with ids = (Question question :: attached items) @ held.ids; title = Some (Option.value held.title ~default:text) }, In)
      | (Thread_session _ | Goal_session _), (Some _ | None) -> out)
  | Question_helped { question; helpers } -> adopt [ Question question ] (List.map (fun (begun : Protocol.helper_begun) -> Question begun.helper) helpers)
  | Question_step { question; _ } | Question_planned { question; _ } | Question_message { question; _ } | Question_answered { question; _ } | Question_failed { question; _ } | Question_arranged { question; _ }
  | Question_widget_undone { question; _ } | Question_widget_preview { preview = { question; _ } } ->
      within [ Question question ] held
  | Question_widget { question; widget; _ } -> adopt [ Question question ] [ Widget widget ]
  | Question_touched { question; read } -> within [ Question question ] (reading read held)
  | Question_acted { question; action } -> within [ Question question ] (reading (acted action) held)
  | Comment_added { comment; thread; target; _ } -> (
      match (thread, target) with
      | Some thread, (In_file _ | On_widget _ | On_node _) -> adopt [ Thread thread ] [ Thread comment ]
      | None, In_file { path; _ } -> Option.fold ~none:out ~some:(fun _ -> ({ held with ids = Thread comment :: held.ids }, In)) (touched held path)
      | None, (On_widget _ | On_node _) -> out)
  | Thread_resolved { thread; _ } -> within [ Thread thread ] held
  | Goal_launched { goal; branch; _ } -> within [ Goal goal ] { held with branch = Some branch }
  | Goal_ended { goal; _ }
  | Goal_measured { goal; _ }
  | Goal_budget_raised { goal; _ }
  | Goal_routed { goal; _ }
  | Goal_asked { goal; _ }
  | Goal_rewound { goal; _ }
  | Goal_followed { goal; _ }
  | Workspace_suggested { goal; _ }
  | Session_set { goal; _ }
  | Session_undone { goal; _ }
  | Widget_aimed { goal; _ }
  | Wheel_taken { goal; _ }
  | Wheel_handed { goal; _ } ->
      within [ Goal goal ] held
  | Widget_made { goal; widget; _ } -> adopt [ Goal goal ] [ Widget widget ]
  | Wheel_interjected { goal; interjection; _ } -> adopt [ Goal goal ] [ Interjection interjection ]
  | Wheel_let_in { interjection; _ } | Wheel_reached { interjection; _ } -> within [ Interjection interjection ] held
  | Design_shot { shot; agent; _ } -> adopt (Option.fold ~none:[] ~some:(fun agent -> [ Agent agent ]) agent) [ Shot shot ]
  | Design_critiqued { shot; _ } -> within [ Shot shot ] held
  | Review_ruled { item; _ } | Review_stood { item; _ } -> (
      match item with Item_diff { diff } -> within [ Diff diff ] held | Item_layer _ | Item_access _ | Item_pull _ -> out)
  | Chat_queued { chat; attachments; _ } ->
      ours chat { held with ids = List.map (fun (attached : Protocol.chat_attachment) -> Attachment attached.file) (Option.value ~default:[] attachments) @ held.ids }
  | Browser_pinned { pin } -> ours pin.session { held with ids = Pin pin.pin :: Attachment pin.crop :: held.ids }
  | Browser_pin_resolved { pin; _ } -> within [ Pin pin ] held
  | Browser_driven _ -> out
  | Chat_placed { session; _ } | Chat_edits_chosen { session; _ } | Pull_review_opened { session; _ } | Pull_review_remarked { session; _ } | Pull_review_dropped { session; _ } | Pull_review_worded { session; _ }
  | Pull_review_sent { session; _ } | Chat_moved { session; _ } | Session_marked { session; _ } -> ours session held
  | Room_opened { conversation; _ }
  | Room_joined { conversation; _ }
  | Room_roles { conversation; _ }
  | Room_narrowed { conversation; _ }
  | Room_task_written { conversation; _ }
  | Room_task_titled { conversation; _ }
  | Room_claimed { conversation; _ }
  | Room_said { conversation; _ }
  | Room_turn_began { conversation; _ }
  | Room_stepped { conversation; _ }
  | Room_acted { conversation; _ }
  | Room_edited { conversation; _ }
  | Room_spoke { conversation; _ }
  | Room_turn_ended { conversation; _ }
  | Room_caught_up { conversation; _ }
  | Room_checkpoint { conversation; _ }
  | Room_agents_set { conversation; _ }
  | Room_agent_paused { conversation; _ }
  | Room_agent_left { conversation; _ }
  | Room_owner_asked { conversation; _ }
  | Room_owner_answered { conversation; _ }
  | Room_spent { conversation; _ }
  | Groom_changed { groom = { conversation; _ } } ->
      ours (Protocol.Thread_session { conversation }) held
  | Widget_installed { widget; _ }
  | Widget_failed { widget; _ }
  | Widget_kept { widget; _ }
  | Widget_waiting { widget; _ }
  | Widget_dropped { widget; _ }
  | Widget_live { widget; _ }
  | Pack_installed { widget; _ } ->
      Option.fold ~none:out ~some:(fun _ -> (held, In)) (shows held widget)
  | Workspace_built _ | Workspace_failed _ | Workspace_fell_back _ -> (held, In)
  | Goal_arranged _ | Goal_unarranged _ | Clip_changed _ | Chat_queue_started _ | Chat_queue_finished _ | Chat_appeared _ | Chat_vanished _ | Chat_access_granted _ | Bar_placed _ | Chat_access_removed _
  | Chat_opener_set _ | Chat_handed _ | Worktree_retired _
  | Mount_online _ | Mount_offline _ | App_installed _ | App_updated _ | App_removed _ | Machine_connected _ | Machine_disconnected _ | Person_invited _
  | Device_paired _ | Device_asked _ | Device_declined _ | Device_revoked _ | Push_subscribed _ | Push_unsubscribed _ | Schedule_created _ | Schedule_paused _ | Schedule_resumed _ | Schedule_deleted _
  | Schedule_fired _ | Viewer_set _ | Layout_committed _ | Arrangement_committed _ | Layer_proposed _
  | Layer_accepted _ | Layer_declined _ | Pull_landed _ | Pull_ruled _ | Pull_ended _ | Member_joined _ | Access_requested _ | Access_asked _ | Access_granted _
  | Access_denied _ | Work_imported _ | Invite_issued _ | Invite_revoked _ | Member_signed_in _ | Member_departed _ | Github_connected _ | Log_repaired _ | Log_set_aside _ ->
      out

type owned = Rights_ask of Protocol.consent_id | Widget_app of string

let shown reader (event : Protocol.event) =
  match reader with
  | Owner -> (Owner, Some event)
  | Guest whose -> (
      ( reader,
        match event.body with
        | Device_paired _ | Device_asked _ | Device_declined _ | Device_revoked _ | Clip_changed _ | Question_widget _ | Question_widget_undone _ | Question_widget_preview _
        | Chat_appeared _ | Chat_vanished _ | Chat_access_granted _ | Chat_access_removed _ | Bar_placed _ ->
            None
        | Consent_asked { asker = For_widget _; call = App_rights _; _ } -> None
        | Widget_installed { widget; _ }
        | Widget_failed { widget; _ }
        | Widget_kept { widget; _ }
        | Widget_waiting { widget; _ }
        | Widget_dropped { widget; _ }
        | Widget_live { widget; _ }
        | Pack_installed { widget; _ }
        | Consent_asked { asker = For_widget widget; _ } -> (
            match whose widget with Owners -> None | Anyones -> Some event)
        | _ -> Some event ))
  | Held held ->
      let held, reach = step held event.body in
      (Held held, match reach with In -> Some event | Out -> None)

let owners events owned =
  List.find_map
    (fun (event : Protocol.event) ->
      match (owned, event.body) with
      | Rights_ask consent, Consent_asked { consent = asked; asker = For_widget _; call = App_rights _; _ } when asked = consent -> Some owned
      | Widget_app app, (Consent_asked { asker = For_widget _; call = App_rights { app = named; _ }; _ } | Chat_access_granted { app = named; _ }) when named = app ->
          Some owned
      | (Rights_ask _ | Widget_app _), _ -> None)
    events

let seen room events = List.fold_left (fun held (event : Protocol.event) -> fst (step held event.body)) (hold room) events
