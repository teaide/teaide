type event = Approve | Request_changes | Comment
type t = { owner : string; repo : string; number : int; commit : string; event : event; body : string }
type error = Misshaped of string

let tool = "pull_request_review_write"

let of_ruling (snapshot : Protocol.pull_snapshot) (ruling : Protocol.pull_ruling) =
  let owner, repo =
    match String.index_opt snapshot.repository '/' with
    | Some slash -> (String.sub snapshot.repository 0 slash, String.sub snapshot.repository (slash + 1) (String.length snapshot.repository - slash - 1))
    | None -> (snapshot.repository, snapshot.repository)
  in
  let event, body = match ruling with Approve_pull -> (Approve, "") | Ask_changes { note } -> (Request_changes, note) | Comment_pull { note } -> (Comment, note) in
  { owner; repo; number = snapshot.number; commit = snapshot.revision; event; body }

let ruling write : Protocol.pull_ruling =
  match write.event with Approve -> Approve_pull | Request_changes -> Ask_changes { note = write.body } | Comment -> Comment_pull { note = write.body }

let arguments write =
  `Assoc
    [
      ("method", `String "create");
      ("owner", `String write.owner);
      ("repo", `String write.repo);
      ("pullNumber", `Int write.number);
      ("commitID", `String write.commit);
      ("event", `String (match write.event with Approve -> "APPROVE" | Request_changes -> "REQUEST_CHANGES" | Comment -> "COMMENT"));
      ("body", `String write.body);
    ]

let of_arguments json =
  let member key = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text key = match member key with `String value -> Some value | _ -> None in
  match (text "method", text "owner", text "repo", member "pullNumber", text "commitID", text "event", text "body") with
  | Some "create", Some owner, Some repo, `Int number, Some commit, Some event, Some body -> (
      match event with
      | "APPROVE" -> Ok { owner; repo; number; commit; event = Approve; body }
      | "REQUEST_CHANGES" -> Ok { owner; repo; number; commit; event = Request_changes; body }
      | "COMMENT" -> Ok { owner; repo; number; commit; event = Comment; body }
      | _ -> Error (`Write (Misshaped (Yojson.Safe.to_string json))))
  | _ -> Error (`Write (Misshaped (Yojson.Safe.to_string json)))
