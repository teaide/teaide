type t = { key : string; session : Protocol.session_ref; project : string option }
type error = Unknown_chat of string

let of_key key =
  let chat, project =
    match String.index_opt key '@' with
    | Some at -> (String.sub key 0 at, Some (String.sub key (at + 1) (String.length key - at - 1)))
    | None -> (key, None)
  in
  let session =
    match String.index_opt chat ':' with
    | Some colon when colon + 1 < String.length chat -> (
        let id = String.sub chat (colon + 1) (String.length chat - colon - 1) in
        match String.sub chat 0 colon with
        | "goal" -> Some (Protocol.Goal_session { goal = Goal_id id })
        | "thread" -> Some (Protocol.Thread_session { conversation = Conversation_id id })
        | _ -> None)
    | Some _ | None -> None
  in
  Option.to_result ~none:(`Room (Unknown_chat key))
    (Option.map (fun session -> { key; session; project = Option.bind project (function "" -> None | named -> Some named) }) session)

let to_key t = t.key
let session t = t.session
let project t = t.project
let names t key = Option.bind (Result.to_option (of_key key)) (fun other -> if other.session = t.session then Some t else None)
