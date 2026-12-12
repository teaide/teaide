type command =
  | Start of { target : Protocol.target; text : Threads.Text.t }
  | Reply of { thread : Protocol.comment_id; text : Threads.Text.t }
  | Resolve of Protocol.comment_id
  | Invite of { name : Person.Name.t; role : Protocol.team_role option; hours : int option; scope : Protocol.invite_scope option }
  | Revoke of string
  | Converse of Protocol.command

let parse project frame =
  let text body =
    Result.map_error
      (function
        | `Text Threads.Text.Empty -> Protocol.Comment_empty
        | `Text Threads.Text.Too_long -> Protocol.Comment_too_long { length = String.length body })
      (Threads.Text.of_string body)
  in
  let bounded kind value =
    match String.length value with
    | 0 -> Error (Protocol.Target_invalid { target = kind })
    | length when length > 256 -> Error (Protocol.Target_invalid { target = kind })
    | _ -> Ok value
  in
  let started target body = Result.map (fun text -> Start { target; text }) (text body) in
  let read command = Result.map (fun parsed -> (command, parsed)) in
  match Protocol.command_of_json (Yojson.Safe.from_string frame) with
  | exception Yojson.Json_error report -> Error (Protocol.Command_not_json { report })
  | Error (`Protocol fault) -> Error (Protocol.Command_unreadable { fault })
  | Ok command -> (
  read command
  @@
  match command with
  | Comment_on_file { room; anchor; head; quote; text = body } -> (
      let within limit value = String.length value > 0 && String.length value <= limit in
      match Doc.parse project room with
      | Ok (Doc.File { path; _ } as doc) when within 2048 anchor && within 2048 head && String.length quote <= 2048 ->
          started
            (Protocol.In_file { path = Workspace.Path.relative path; room = Doc.to_string doc; anchor; head; quote })
            body
      | Ok (Doc.File _ | Doc.Session) | Error (`Doc _) -> Error (Protocol.Room_invalid { room }))
  | Comment_on_widget { widget = Widget_id id as widget; text = body } ->
      Result.bind (bounded "widget" id) (fun _ -> started (Protocol.On_widget { widget }) body)
  | Comment_on_node { node; text = body } ->
      Result.bind (bounded "node" node) (fun node -> started (Protocol.On_node { node }) body)
  | Comment_reply { thread; text = body } -> Result.map (fun text -> Reply { thread; text }) (text body)
  | Thread_resolve { thread } -> Ok (Resolve thread)
  | Invite_revoke { invite } -> Ok (Revoke invite)
  | Person_invite { name; role; hours; scope } ->
      Result.map_error
        (function
          | `Name Person.Name.Empty -> Protocol.Name_empty
          | `Name Person.Name.Too_long -> Protocol.Name_too_long { name }
          | `Name Person.Name.Not_text -> Protocol.Name_not_text { name })
        (Result.map (fun name -> Invite { name; role; hours; scope }) (Person.Name.of_string name))
  | (Conversation_ask _ | Conversation_reply _ | Conversation_fork _ | Conversation_set _) as command -> Ok (Converse command)
  | other ->
      Error
        (Protocol.Wrong_channel
           { kind = (match Protocol.command_to_json other with `Assoc (("kind", `String kind) :: _) -> kind | _ -> "") }))

let carried (event : Protocol.event) =
  match event.body with
  | Person_invited _ | Comment_added _ | Thread_resolved _ | Invite_issued _ | Invite_revoked _ | Member_departed _ -> Some event
  | _ -> None

let frame inbound = Yojson.Safe.to_string (Protocol.inbound_to_json inbound)
