let kind : Protocol.chat_subject -> Protocol.subject_kind = function
  | File_changed_subject _ -> Subject_file_changed
  | File_read_subject _ -> Subject_file_read
  | Changes_subject _ -> Subject_changes
  | Link_subject _ -> Subject_link
  | Command_ran_subject _ -> Subject_command_ran

let kinds : Protocol.subject_kind list = [ Subject_file_changed; Subject_file_read; Subject_changes; Subject_link; Subject_command_ran ]

let kind_to_string : Protocol.subject_kind -> string = function
  | Subject_file_changed -> "file.changed"
  | Subject_file_read -> "file.read"
  | Subject_changes -> "changes"
  | Subject_link -> "link"
  | Subject_command_ran -> "command.ran"

let fields : Protocol.subject_kind -> (string * string) list = function
  | Subject_file_changed ->
      [
        ("checkout", "the folder of the checkout the chat works in");
        ("path", "the file's path inside it");
        ("before", "the file's text before the chat changed it");
        ("after", "its text now");
        ("standing", "\"undecided\", \"accepted\" or \"discarded\", the person's ruling");
      ]
  | Subject_file_read -> [ ("checkout", "the folder of the checkout the chat works in"); ("path", "the file's path inside it"); ("line", "the line it points at, or null") ]
  | Subject_changes -> [ ("chat", "the chat: [\"goal\", { goal }] or [\"thread\", { conversation }]") ]
  | Subject_link -> [ ("url", "the address, http or https") ]
  | Subject_command_ran -> [ ("command", "the command line"); ("outcome", "[\"done\", { seconds }] or [\"failed\", { code }]") ]

let line : Protocol.subject_kind -> string = function
  | Subject_file_changed -> "an Edited line"
  | Subject_file_read -> "a Read line"
  | Subject_changes -> "Changed N files"
  | Subject_link -> "a link in the words"
  | Subject_command_ran -> "a Ran line"

let kind_of_string text = List.find_opt (fun kind -> kind_to_string kind = text) kinds

let links text =
  let length = String.length text in
  let ends = function ' ' | '\n' | '\t' | '\r' | ')' | ']' | '>' | '"' | '\'' | '`' | '<' -> true | _ -> false in
  let rec from at found =
    let starts prefix = at + String.length prefix <= length && String.sub text at (String.length prefix) = prefix in
    match at >= length with
    | true -> List.rev found
    | false when starts "https://" || starts "http://" ->
        let rec stop at = if at < length && not (ends text.[at]) then stop (at + 1) else at in
        let last = stop at in
        let url =
          let rec trimmed url = match String.length url with 0 -> url | n when String.contains ".,;:!?" url.[n - 1] -> trimmed (String.sub url 0 (n - 1)) | _ -> url in
          trimmed (String.sub text at (last - at))
        in
        from last (if List.mem url found || String.ends_with ~suffix:"//" url then found else url :: found)
    | false -> from (at + 1) found
  in
  from 0 []

let of_entry ~checkout ~changes (entry : Protocol.chat_entry) : Protocol.chat_subject list =
  match entry with
  | Chat_acted { action = Action_read { path; lines = _ } } -> [ File_read_subject { checkout; path; line = None } ]
  | Chat_acted { action = Action_ran { command; outcome; why = _; output = _ } } -> [ Command_ran_subject { command; outcome } ]
  | Chat_acted { action = Action_web_read { url; _ } } -> [ Link_subject { url } ]
  | Chat_acted
      {
        action =
          ( Action_searched _ | Action_looked _ | Action_listed _ | Action_cloned _ | Action_opened _ | Action_worktree_made _ | Action_model_switched _ | Action_called _
          | Action_failed _ | Action_calls_spent _ | Action_kept _ | Action_web_searched _ | Action_browsed _ | Action_served _ | Action_changes_shown | Action_pull_opened _ | Action_review_suggested );
      } ->
      []
  | Chat_edited { diff } ->
      List.filter_map
        (fun (change : Protocol.chat_change) ->
          match change.diff = diff with
          | true -> Some (Protocol.File_changed_subject { checkout; path = change.file; before = change.before; after = change.after; standing = change.standing })
          | false -> None)
        changes
  | Chat_answered { text; _ } | Chat_said { text; _ } -> List.map (fun url -> Protocol.Link_subject { url }) (links text)
  | Chat_agent_said { text; _ } -> List.map (fun url -> Protocol.Link_subject { url }) (links text)
  | Chat_agent_acted { action = Action_read { path; lines = _ }; _ } -> [ File_read_subject { checkout; path; line = None } ]
  | Chat_agent_acted { action = Action_ran { command; outcome; why = _; output = _ }; _ } -> [ Command_ran_subject { command; outcome } ]
  | Chat_agent_acted _ | Chat_agent_edited _ | Chat_gave _ | Chat_planned | Chat_checkpoint _ -> []
  | Chat_asked _ | Chat_unanswered _ | Chat_failed_reply _ | Chat_paused _ | Chat_workspaces _ | Chat_made _ | Chat_widget_running _ | Chat_widget_undone _ | Chat_offered _ | Chat_moved_line _ | Chat_activity _ | Chat_groomed _ | Chat_helped _ | Chat_plan _ -> []
