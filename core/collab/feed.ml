type command =
  | Start of { target : Protocol.target; text : Threads.Text.t }
  | Reply of { thread : Protocol.comment_id; text : Threads.Text.t }
  | Resolve of Protocol.comment_id
  | Invite of Person.Name.t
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
  match Protocol.command_of_json (Yojson.Safe.from_string frame) with
  | exception Yojson.Json_error report -> Error (Protocol.Command_not_json { report })
  | Error (`Protocol fault) -> Error (Protocol.Command_unreadable { fault })
  | Ok (Comment_on_file { room; anchor; head; quote; text = body }) -> (
      let within limit value = String.length value > 0 && String.length value <= limit in
      match Doc.parse project room with
      | Ok (Doc.File { path; _ } as doc) when within 2048 anchor && within 2048 head && String.length quote <= 2048 ->
          started
            (Protocol.In_file { path = Workspace.Path.relative path; room = Doc.to_string doc; anchor; head; quote })
            body
      | Ok (Doc.File _ | Doc.Session) | Error (`Doc _) -> Error (Protocol.Room_invalid { room }))
  | Ok (Comment_on_widget { widget = Widget_id id as widget; text = body }) ->
      Result.bind (bounded "widget" id) (fun _ -> started (Protocol.On_widget { widget }) body)
  | Ok (Comment_on_node { node; text = body }) ->
      Result.bind (bounded "node" node) (fun node -> started (Protocol.On_node { node }) body)
  | Ok (Comment_reply { thread; text = body }) -> Result.map (fun text -> Reply { thread; text }) (text body)
  | Ok (Thread_resolve { thread }) -> Ok (Resolve thread)
  | Ok (Person_invite { name }) ->
      Result.map_error
        (function
          | `Name Person.Name.Empty -> Protocol.Name_empty
          | `Name Person.Name.Too_long -> Protocol.Name_too_long { name }
          | `Name Person.Name.Not_text -> Protocol.Name_not_text { name })
        (Result.map (fun name -> Invite name) (Person.Name.of_string name))
  | Ok ((Conversation_ask _ | Conversation_reply _ | Conversation_fork _ | Conversation_set _) as command) -> Ok (Converse command)
  | Ok other ->
      Error
        (Protocol.Wrong_channel
           { kind = (match Protocol.command_to_json other with `Assoc (("kind", `String kind) :: _) -> kind | _ -> "") })

let carried (event : Protocol.event) =
  match event.body with
  | Person_invited _ | Comment_added _ | Thread_resolved _ -> Some event
  | _ -> None

let frame inbound = Yojson.Safe.to_string (Protocol.inbound_to_json inbound)
