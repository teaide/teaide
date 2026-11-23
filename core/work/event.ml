type kind = Issue | Board
type category = To_do | In_progress | Done
type status = { name : string; category : category }
type source = Jira | Notion
type origin = { source : source; key : string; url : string }
type relation = Blocks | Relates | Duplicates | Clones | Child_of | Named of string
type direction = Outward | Inward
type target = Native of Chat.Ulid.t | Foreign of origin

type field =
  | Title of string
  | Body of string
  | Status of status
  | Assignee of string option
  | Labels of string list
  | Columns of string list
  | Card of { issue : Chat.Ulid.t; column : string option }

type change =
  | Created of kind
  | Set of field
  | Linked of { relation : relation; direction : direction; target : target }
  | Commented of string
  | Imported of origin

type t = { id : Chat.Ulid.t; subject : Chat.Ulid.t; stamp : Chat.Stamp.t; author : Chat.Author.t; change : change }

type refusal =
  | Not_object
  | Missing of string
  | Bad_id of { field : string; refusal : Chat.Ulid.refusal }
  | Bad_author of Chat.Author.refusal
  | Unknown_tag of { field : string; tag : string }

let register = function
  | Title _ -> "title"
  | Body _ -> "body"
  | Status _ -> "status"
  | Assignee _ -> "assignee"
  | Labels _ -> "labels"
  | Columns _ -> "columns"
  | Card { issue; _ } -> "card:" ^ Chat.Ulid.to_string issue

let category_of_string = function "done" -> Done | "in_progress" | "indeterminate" -> In_progress | _ -> To_do
let category_to_string = function To_do -> "to_do" | In_progress -> "in_progress" | Done -> "done"
let source_to_string = function Jira -> "jira" | Notion -> "notion"
let compare one other = match Chat.Stamp.compare one.stamp other.stamp with 0 -> Chat.Ulid.compare one.id other.id | order -> order

let to_json { id; subject; stamp; author; change } =
  let ulid value = `String (Chat.Ulid.to_string value) in
  let tagged tag fields = `Assoc (("tag", `String tag) :: fields) in
  let origin { source; key; url } = `Assoc [ ("source", `String (source_to_string source)); ("key", `String key); ("url", `String url) ] in
  let text value = `String value in
  let optional value = Option.fold ~none:`Null ~some:text value in
  `Assoc
    [
      ("id", ulid id);
      ("subject", ulid subject);
      ("time", `Int stamp.time);
      ("count", `Int stamp.count);
      ("author", Chat.Author.to_json author);
      ( "change",
        match change with
        | Created Issue -> tagged "created" [ ("kind", `String "issue") ]
        | Created Board -> tagged "created" [ ("kind", `String "board") ]
        | Set field ->
            tagged "set"
              [
                ( "field",
                  match field with
                  | Title value -> tagged "title" [ ("value", text value) ]
                  | Body value -> tagged "body" [ ("value", text value) ]
                  | Status { name; category } -> tagged "status" [ ("name", text name); ("category", text (category_to_string category)) ]
                  | Assignee value -> tagged "assignee" [ ("value", optional value) ]
                  | Labels values -> tagged "labels" [ ("value", `List (List.map text values)) ]
                  | Columns values -> tagged "columns" [ ("value", `List (List.map text values)) ]
                  | Card { issue; column } -> tagged "card" [ ("issue", ulid issue); ("column", optional column) ] );
              ]
        | Linked { relation; direction; target } ->
            tagged "linked"
              [
                ( "relation",
                  match relation with
                  | Blocks -> text "blocks"
                  | Relates -> text "relates"
                  | Duplicates -> text "duplicates"
                  | Clones -> text "clones"
                  | Child_of -> text "child_of"
                  | Named name -> tagged "named" [ ("name", text name) ] );
                ("direction", text (match direction with Outward -> "outward" | Inward -> "inward"));
                ("target", match target with Native id -> tagged "native" [ ("id", ulid id) ] | Foreign found -> tagged "foreign" [ ("origin", origin found) ]);
              ]
        | Commented value -> tagged "commented" [ ("text", text value) ]
        | Imported found -> tagged "imported" [ ("origin", origin found) ] );
    ]

let of_json json =
  let ( let* ) = Result.bind in
  let member name = function `Assoc fields -> List.assoc_opt name fields | _ -> None in
  let text name json = match member name json with Some (`String value) -> Ok value | Some _ | None -> Error (`Event (Missing name)) in
  let number name json = match member name json with Some (`Int value) -> Ok value | Some _ | None -> Error (`Event (Missing name)) in
  let ulid name json = Result.bind (text name json) (fun value -> Result.map_error (fun (`Ulid refusal) -> `Event (Bad_id { field = name; refusal })) (Chat.Ulid.of_string value)) in
  let optional name json = match member name json with Some (`String value) -> Ok (Some value) | Some `Null | None -> Ok None | Some _ -> Error (`Event (Missing name)) in
  let texts name json =
    match member name json with
    | Some (`List items) ->
        List.fold_right (fun item kept -> Result.bind kept (fun kept -> match item with `String value -> Ok (value :: kept) | _ -> Error (`Event (Missing name)))) items (Ok [])
    | Some _ | None -> Error (`Event (Missing name))
  in
  let unknown field tag = Error (`Event (Unknown_tag { field; tag })) in
  let origin json =
    let* source = Result.bind (text "source" json) (function "jira" -> Ok Jira | "notion" -> Ok Notion | other -> unknown "source" other) in
    let* key = text "key" json in
    let* url = text "url" json in
    Ok { source; key; url }
  in
  let within name json = Option.to_result ~none:(`Event (Missing name)) (member name json) in
  match json with
  | `Assoc _ ->
      let* id = ulid "id" json in
      let* subject = ulid "subject" json in
      let* time = number "time" json in
      let* count = number "count" json in
      let* stamp = Option.to_result ~none:(`Event (Missing "time")) (Chat.Stamp.make ~time ~count) in
      let* author = Result.bind (within "author" json) (fun found -> Result.map_error (fun (`Author refusal) -> `Event (Bad_author refusal)) (Chat.Author.of_json found)) in
      let* change = within "change" json in
      let* change =
        match text "tag" change with
        | Ok "created" -> Result.bind (text "kind" change) (function "issue" -> Ok (Created Issue) | "board" -> Ok (Created Board) | other -> unknown "kind" other)
        | Ok "set" ->
            let* field = within "field" change in
            let* field =
              match text "tag" field with
              | Ok "title" -> Result.map (fun value -> Title value) (text "value" field)
              | Ok "body" -> Result.map (fun value -> Body value) (text "value" field)
              | Ok "status" ->
                  let* name = text "name" field in
                  let* category = text "category" field in
                  Ok (Status { name; category = category_of_string category })
              | Ok "assignee" -> Result.map (fun value -> Assignee value) (optional "value" field)
              | Ok "labels" -> Result.map (fun values -> Labels values) (texts "value" field)
              | Ok "columns" -> Result.map (fun values -> Columns values) (texts "value" field)
              | Ok "card" ->
                  let* issue = ulid "issue" field in
                  let* column = optional "column" field in
                  Ok (Card { issue; column })
              | Ok other -> unknown "field" other
              | Error refusal -> Error refusal
            in
            Ok (Set field)
        | Ok "linked" ->
            let* relation =
              match member "relation" change with
              | Some (`String "blocks") -> Ok Blocks
              | Some (`String "relates") -> Ok Relates
              | Some (`String "duplicates") -> Ok Duplicates
              | Some (`String "clones") -> Ok Clones
              | Some (`String "child_of") -> Ok Child_of
              | Some (`String other) -> unknown "relation" other
              | Some (`Assoc _ as named) -> Result.map (fun name -> Named name) (text "name" named)
              | Some _ | None -> Error (`Event (Missing "relation"))
            in
            let* direction = Result.bind (text "direction" change) (function "outward" -> Ok Outward | "inward" -> Ok Inward | other -> unknown "direction" other) in
            let* target = within "target" change in
            let* target =
              match text "tag" target with
              | Ok "native" -> Result.map (fun id -> Native id) (ulid "id" target)
              | Ok "foreign" -> Result.bind (within "origin" target) (fun found -> Result.map (fun found -> Foreign found) (origin found))
              | Ok other -> unknown "target" other
              | Error refusal -> Error refusal
            in
            Ok (Linked { relation; direction; target })
        | Ok "commented" -> Result.map (fun value -> Commented value) (text "text" change)
        | Ok "imported" -> Result.bind (within "origin" change) (fun found -> Result.map (fun found -> Imported found) (origin found))
        | Ok other -> unknown "change" other
        | Error refusal -> Error refusal
      in
      Ok { id; subject; stamp; author; change }
  | _ -> Error (`Event Not_object)
