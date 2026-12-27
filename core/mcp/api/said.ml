let rec flat : Yojson.Safe.t -> string = function
  | `String text -> text
  | `Int number -> string_of_int number
  | `Intlit number -> number
  | `Float number -> Printf.sprintf "%g" number
  | `Bool true -> "yes"
  | `Bool false -> "no"
  | `Null -> "none"
  | `List [ `String case; `Assoc fields ] -> String.concat " " (case :: List.map (fun (_, value) -> flat value) fields)
  | `List items -> String.concat ", " (List.map flat items)
  | `Assoc fields -> "{" ^ String.concat ", " (List.map (fun (key, value) -> key ^ ": " ^ flat value) fields) ^ "}"

let details = function
  | `Assoc fields -> String.concat "\n" (List.filter_map (fun (key, value) -> match value with `Null -> None | _ -> Some (key ^ ": " ^ flat value)) fields)
  | other -> flat other

let command ~agent (command : Protocol.command) =
  let quoted text =
    let line = String.concat " " (List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) text))) in
    let rec cut at = if at > 0 && Char.code line.[at] land 0xC0 = 0x80 then cut (at - 1) else at in
    "“" ^ (if String.length line > 80 then String.sub line 0 (cut 77) ^ "…" else line) ^ "”"
  in
  let role : Protocol.team_role -> string = function Role_guest -> "Guest" | Role_member -> "Member" | Role_builder -> "Builder" | Role_approver -> "Approver" in
  String.map (function '\n' | '\r' -> ' ' | c -> c)
  @@
  match command with
  | Person_invite { name; role = given; hours; scope; audience } ->
      Printf.sprintf "invite %s to %s as %s for %d hours%s" name
        (match scope with Some (Scope_chat _) -> "this chat" | Some Scope_project | None -> "this project")
        (role (Option.value ~default:Protocol.Role_member given))
        (Option.value ~default:72 hours)
        (match audience with Some Audience_anyone -> ", with a link anyone can open" | Some Audience_company -> ", with a link only your company can open" | None -> "")
  | Invite_revoke { invite } -> "revoke the invite link " ^ invite ^ ", which then admits nobody"
  | Device_pair _ -> "pair a new phone or tablet with this computer"
  | Device_revoke { device = Device_id device } -> "unpair the device " ^ device
  | Push_test { device = Device_id device } -> "send a test notification to the device " ^ device
  | Wifi_set { switch = Wifi_on } -> "let phones on this Wi-Fi reach this computer"
  | Wifi_set { switch = Wifi_off } -> "stop phones on this Wi-Fi reaching this computer"
  | Cloud_sign_in { way = Cloud_with { provider } } -> "sign this computer in to your TeaIDE account with " ^ provider
  | Cloud_sign_in { way = Cloud_at_work { email } } -> "sign this computer in to your TeaIDE account with the sign-in of " ^ email
  | Cloud_sign_in { way = Cloud_by_name { name } } -> "sign this computer in to your TeaIDE account as " ^ name
  | Cloud_sign_in_stop -> "stop signing this computer in"
  | Cloud_sign_in_reopen -> "open the sign-in page in the browser again"
  | Cloud_sign_out -> "sign this computer out of your TeaIDE account"
  | Cloud_revoke { device } -> "remove the device " ^ device ^ " from your TeaIDE account"
  | Cloud_company { act = Company_found { name; email } } -> Printf.sprintf "set up the company %s in the TeaIDE cloud with the work email %s" name email
  | Cloud_company { act = Company_check } -> "look for the company domain's record now"
  | Cloud_company { act = Company_ruled { rule = Company_unless_chosen } } -> "let your colleagues also share with people outside the company"
  | Cloud_company { act = Company_ruled { rule = Company_only } } -> "keep what your colleagues share inside the company; links open to anyone stop"
  | Cloud_company { act = Company_admin { email } } -> "make " ^ email ^ " an admin of your company"
  | Room_agents_rule { agents = Room_agent_only; _ } -> "keep this chat to its own agent"
  | Room_agents_rule { agents = Bring_own _; _ } -> "let people bring their own agents into this chat"
  | Room_offers _ -> "see which agents this device can bring"
  | Room_bring { runtime = Runtime_codex; _ } -> "bring your Codex into this chat"
  | Room_bring { runtime = Runtime_claude_code; _ } -> "bring your Claude Code into this chat"
  | Room_agent_pause { conversation; agent = key; state = Brought_paused } -> "pause " ^ agent (Some conversation) key
  | Room_agent_pause { conversation; agent = key; state = Brought_working } -> "let " ^ agent (Some conversation) key ^ " work again"
  | Room_agent_remove { conversation; agent = key } -> "take " ^ agent (Some conversation) key ^ " out of this chat"
  | Room_owner_answer { conversation; agent = key; answer; _ } ->
      "answer " ^ agent (Some conversation) key ^ ": " ^ (match answer with Owner_yes -> "yes" | Owner_no -> "no" | Owner_always -> "yes, from now on")
  | Groom_step { step = Groom_begin; _ } -> "have two models think this chat's task through"
  | Groom_step { step = Groom_decline; _ } -> "start this chat's task without a second model"
  | Groom_step { step = Groom_answer _; _ } -> "answer what the two models ask about this chat's task"
  | Groom_step { step = Groom_decide; _ } -> "leave the questions about this chat's task to the two models"
  | Groom_step { step = Groom_change; _ } -> "change the answers about this chat's task"
  | Groom_step { step = Groom_start; _ } -> "start this chat's task"
  | Groom_step { step = Groom_stop; _ } -> "stop the two models thinking this chat's task through"
  | Chat_say { text; groom_with = Some _; _ } -> "have two models think " ^ quoted text ^ " through in this chat"
  | Chat_say { text; session; addressed = Some key; _ } ->
      "ask " ^ agent (match session with Some (Thread_session { conversation }) -> Some conversation | Some (Goal_session _) | None -> None) key ^ ": " ^ quoted text
  | Chat_say { text; addressed = None; _ } -> "say " ^ quoted text ^ " in this chat"
  | Presence_read -> "see who is here"
  | Question_look _ -> "see the command this chat runs now"
  | Question_skip _ -> "end the command this chat runs now"
  | Presence_typing { state = Typing_in _ } -> "show you typing in this chat"
  | Presence_typing { state = Typing_stopped } -> "stop showing you typing"
  | Queue_list _ -> "read this chat's queue"
  | Queue_raise { number; _ } -> Printf.sprintf "move queued message %d one place up" number
  | Queue_send { number; _ } -> Printf.sprintf "send queued message %d now" number
  | Queue_remove { number; _ } -> Printf.sprintf "take queued message %d out of the queue" number
  | Spend_read _ -> "read what this room's agents spent"
  | Plan_read _ -> "read this room's plan"
  | Plan_write { title; _ } -> "add " ^ quoted title ^ " to this room's plan"
  | Plan_retitle { task; title; _ } -> Printf.sprintf "rename task %d of the plan to %s" task (quoted title)
  | Plan_give { conversation; task; agent = key; _ } -> Printf.sprintf "give task %d of the plan to %s" task (agent (Some conversation) key)
  | Browser_open { url } -> "open " ^ url ^ " in the shared browser"
  | Browser_input { input = Input_text { text } } -> "type " ^ quoted text ^ " on the shared browser's page"
  | Browser_input { input = Input_key { key } } -> "press " ^ key ^ " on the shared browser's page"
  | Browser_input { input = Input_down _ | Input_up _ | Input_move _ | Input_wheel _ } -> "use the shared browser's page, taking it from the agent"
  | Browser_go { go = Go_back } -> "go back in the shared browser"
  | Browser_go { go = Go_forward } -> "go forward in the shared browser"
  | Browser_go { go = Go_reload } -> "reload the shared browser's page"
  | Browser_input { input = Input_edit { edit = Edit_select_all } } -> "select everything on the shared browser's page"
  | Browser_input { input = Input_edit { edit = Edit_undo } } -> "undo on the shared browser's page"
  | Browser_input { input = Input_edit { edit = Edit_redo } } -> "redo on the shared browser's page"
  | Browser_copy { take = Take_copy } -> "read the text selected on the shared browser's page"
  | Browser_copy { take = Take_cut } -> "cut the text selected on the shared browser's page"
  | Browser_hand_back -> "hand the shared browser back to the agent"
  | Browser_pin { words; _ } -> "pin " ^ quoted words ^ " on the shared browser's page and send it to this chat"
  | Browser_resolve { pin } -> Printf.sprintf "resolve pin %d on the shared browser's page" pin
  | Browser_forget { origin = Some origin } -> "sign the shared browser out of " ^ origin
  | Browser_forget { origin = None } -> "sign the shared browser out of every site"
  | other ->
      let kind = Protocol.command_kind other in
      Option.fold ~none:("run " ^ kind)
        ~some:(fun (known : Schema.command) ->
          let about = String.trim known.about in
          let about = if String.ends_with ~suffix:"." about then String.sub about 0 (String.length about - 1) else about in
          String.uncapitalize_ascii about)
        (List.find_opt (fun (known : Schema.command) -> known.kind = kind) Schema.protocol.commands)

let tool ~about arguments =
  let sentence =
    let about = String.trim about in
    let clause = String.trim (match List.sort compare (List.filter_map (String.index_opt about) [ '.'; ':'; ';' ]) with first :: _ -> String.sub about 0 first | [] -> about) in
    let rec yours text =
      let rec found at = if at + 10 > String.length text then None else if String.sub text at 10 = "the person" then Some at else found (at + 1) in
      Option.fold ~none:text
        ~some:(fun at ->
          let rest = String.sub text (at + 10) (String.length text - at - 10) in
          if String.starts_with ~prefix:"'s" rest then String.sub text 0 at ^ "your" ^ yours (String.sub rest 2 (String.length rest - 2))
          else String.sub text 0 at ^ "you" ^ yours rest)
        (found 0)
    in
    yours clause
  in
  let short =
    match arguments with
    | `Assoc fields ->
        List.filter_map
          (fun (key, value) ->
            match value with
            | (`String _ | `Int _ | `Float _) as value when key <> "caller" && String.length (flat value) <= 40 -> Some (key ^ " " ^ flat value)
            | _ -> None)
          fields
    | _ -> []
  in
  String.map (function '\n' | '\r' -> ' ' | c -> c)
  @@ sentence
  ^ match List.filteri (fun at _ -> at < 3) short with [] -> "" | kept -> " (" ^ String.concat ", " kept ^ ")"
