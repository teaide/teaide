type turn =
  | Said of { text : string; context : Protocol.context_item list }
  | Answered of { reply_to : Ulid.t; text : string; sources : Protocol.citation list; tokens : int }
  | Unanswered of { reply_to : Ulid.t; fault : Protocol.question_fault }
  | Moved of { into : string; kind : Protocol.project_kind; by : Protocol.chat_mover }
  | Acted of Protocol.chat_action

type place = { worktree : string; branch : string option }
type pin = Pinned | Unpinned
type shelf = Active | Archived
type visibility = Private | Shared

type bound = Answered_in of { place : Native_session.place; reply : Ulid.t } | Fork_of of Native_session.place

type change =
  | Turn of { turn : turn; quoted : Ulid.t option }
  | Forked of { source : Ulid.t; through : Ulid.t }
  | Titled of string
  | Pin of pin
  | Shelf of shelf
  | Visibility of visibility
  | Deleted
  | Hidden
  | Placed of { project : Ulid.t; place : place }
  | Linked of place
  | Bound of bound

type t = { id : Ulid.t; conversation : Ulid.t; stamp : Stamp.t; author : Author.t; change : change }
type reach = Published | Local

type refusal =
  | Not_object
  | Missing of string
  | Bad_id of { field : string; refusal : Ulid.refusal }
  | Bad_author of Author.refusal
  | Bad_part of { field : string; fault : Protocol.fault }
  | Bad_place of string
  | Unknown_change of string
  | Bad_session

let place ~worktree ~branch =
  match (worktree, Filename.is_relative worktree) with
  | "", _ | _, false -> Error (`Event (Bad_place worktree))
  | _, true -> Ok { worktree; branch = Option.bind branch (fun name -> if String.trim name = "" then None else Some name) }

let compare one other = match Stamp.compare one.stamp other.stamp with 0 -> Ulid.compare one.id other.id | order -> order
let reach t =
  match t.change with
  | Pin _ | Shelf _ | Hidden | Bound _ -> Local
  | Turn _ | Forked _ | Titled _ | Visibility _ | Deleted | Placed _ | Linked _ -> Published

let to_json { id; conversation; stamp; author; change } =
  let ulid value = `String (Ulid.to_string value) in
  let tagged tag fields = `Assoc (("tag", `String tag) :: fields) in
  let placed { worktree; branch } = [ ("worktree", `String worktree); ("branch", Option.fold ~none:`Null ~some:(fun name -> `String name) branch) ] in
  let turned quoted tag fields = tagged tag (fields @ Option.fold ~none:[] ~some:(fun quoted -> [ ("quoted", ulid quoted) ]) quoted) in
  `Assoc
    [
      ("id", ulid id);
      ("conversation", ulid conversation);
      ("time", `Int stamp.time);
      ("count", `Int stamp.count);
      ("author", Author.to_json author);
      ( "change",
        match change with
        | Turn { turn = Said { text; context }; quoted } ->
            turned quoted "said" [ ("text", `String text); ("context", `List (List.map Protocol.context_item_to_json context)) ]
        | Turn { turn = Answered { reply_to; text; sources; tokens }; quoted } ->
            turned quoted "answered"
              [
                ("reply_to", ulid reply_to);
                ("text", `String text);
                ("sources", `List (List.map Protocol.citation_to_json sources));
                ("tokens", `Int tokens);
              ]
        | Turn { turn = Unanswered { reply_to; fault }; quoted } ->
            turned quoted "unanswered" [ ("reply_to", ulid reply_to); ("fault", Protocol.question_fault_to_json fault) ]
        | Turn { turn = Moved { into; kind; by }; quoted } ->
            turned quoted "moved" [ ("into", `String into); ("kind", Protocol.project_kind_to_json kind); ("by", Protocol.chat_mover_to_json by) ]
        | Turn { turn = Acted action; quoted } -> turned quoted "acted" [ ("action", Protocol.chat_action_to_json action) ]
        | Forked { source; through } -> tagged "forked" [ ("source", ulid source); ("through", ulid through) ]
        | Titled title -> tagged "titled" [ ("title", `String title) ]
        | Pin Pinned -> tagged "pinned" []
        | Pin Unpinned -> tagged "unpinned" []
        | Shelf Archived -> tagged "archived" []
        | Shelf Active -> tagged "restored" []
        | Visibility Shared -> tagged "shared" []
        | Visibility Private -> tagged "unshared" []
        | Deleted -> tagged "deleted" []
        | Hidden -> tagged "hidden" []
        | Placed { project; place } -> tagged "placed" (("project", ulid project) :: placed place)
        | Linked place -> tagged "linked" (placed place)
        | Bound (Answered_in { place; reply }) -> tagged "bound" ((("reply", ulid reply) :: Native_session.place_to_json place) @ [ ("kind", `String "answered") ])
        | Bound (Fork_of place) -> tagged "bound" (Native_session.place_to_json place @ [ ("kind", `String "fork") ]) );
    ]

let of_json json =
  let ( let* ) = Result.bind in
  let fields_of = function `Assoc fields -> Ok fields | _ -> Error (`Event Not_object) in
  let* fields = fields_of json in
  let member fields name = List.assoc_opt name fields in
  let text fields name = match member fields name with Some (`String value) -> Ok value | Some _ | None -> Error (`Event (Missing name)) in
  let number fields name = match member fields name with Some (`Int value) -> Ok value | Some _ | None -> Error (`Event (Missing name)) in
  let ulid fields name =
    let* written = text fields name in
    Result.map_error (fun (`Ulid refusal) -> `Event (Bad_id { field = name; refusal })) (Ulid.of_string written)
  in
  let part fields name decode = Result.map_error (fun (`Protocol fault) -> `Event (Bad_part { field = name; fault })) (decode (Option.value ~default:`Null (member fields name))) in
  let parts fields name decode =
    match member fields name with
    | Some (`List items) ->
        List.fold_right (fun item done_ -> Result.bind done_ (fun kept -> Result.map (fun one -> one :: kept) (part [ (name, item) ] name decode))) items (Ok [])
    | Some _ | None -> Error (`Event (Missing name))
  in
  let* id = ulid fields "id" in
  let* conversation = ulid fields "conversation" in
  let* time = number fields "time" in
  let* count = number fields "count" in
  let* stamp = Option.to_result ~none:(`Event (Missing "time")) (Stamp.make ~time ~count) in
  let* author = Result.map_error (fun (`Author refusal) -> `Event (Bad_author refusal)) (Author.of_json (Option.value ~default:`Null (member fields "author"))) in
  let* changed = fields_of (Option.value ~default:`Null (member fields "change")) in
  let* quoted = match member changed "quoted" with None | Some `Null -> Ok None | Some _ -> Result.map Option.some (ulid changed "quoted") in
  let turn turn = Ok (Turn { turn; quoted }) in
  let located fields =
    let* worktree = text fields "worktree" in
    match member fields "branch" with
    | None | Some `Null -> place ~worktree ~branch:None
    | Some (`String name) -> place ~worktree ~branch:(Some name)
    | Some _ -> Error (`Event (Missing "branch"))
  in
  let* change =
    match member changed "tag" with
    | Some (`String "said") ->
        let* text = text changed "text" in
        let* context = parts changed "context" Protocol.context_item_of_json in
        turn (Said { text; context })
    | Some (`String "answered") ->
        let* reply_to = ulid changed "reply_to" in
        let* text = text changed "text" in
        let* sources = parts changed "sources" Protocol.citation_of_json in
        let* tokens = number changed "tokens" in
        turn (Answered { reply_to; text; sources; tokens })
    | Some (`String "unanswered") ->
        let* reply_to = ulid changed "reply_to" in
        let* fault = part changed "fault" Protocol.question_fault_of_json in
        turn (Unanswered { reply_to; fault })
    | Some (`String "moved") ->
        let* into = text changed "into" in
        let* kind = part changed "kind" Protocol.project_kind_of_json in
        let* by = part changed "by" Protocol.chat_mover_of_json in
        turn (Moved { into; kind; by })
    | Some (`String "acted") -> Result.bind (part changed "action" Protocol.chat_action_of_json) (fun action -> turn (Acted action))
    | Some (`String "forked") ->
        let* source = ulid changed "source" in
        let* through = ulid changed "through" in
        Ok (Forked { source; through })
    | Some (`String "titled") -> Result.map (fun title -> Titled title) (text changed "title")
    | Some (`String "pinned") -> Ok (Pin Pinned)
    | Some (`String "unpinned") -> Ok (Pin Unpinned)
    | Some (`String "archived") -> Ok (Shelf Archived)
    | Some (`String "restored") -> Ok (Shelf Active)
    | Some (`String "shared") -> Ok (Visibility Shared)
    | Some (`String "unshared") -> Ok (Visibility Private)
    | Some (`String "deleted") -> Ok Deleted
    | Some (`String "hidden") -> Ok Hidden
    | Some (`String "placed") ->
        let* project = ulid changed "project" in
        Result.map (fun place -> Placed { project; place }) (located changed)
    | Some (`String "linked") -> Result.map (fun place -> Linked place) (located changed)
    | Some (`String "bound") -> (
        match (Native_session.place_of_json changed, member changed "kind") with
        | Some place, Some (`String "answered") -> Result.map (fun reply -> Bound (Answered_in { place; reply })) (ulid changed "reply")
        | Some place, Some (`String "fork") -> Ok (Bound (Fork_of place))
        | Some _, _ | None, _ -> Error (`Event Bad_session))
    | Some (`String other) -> Error (`Event (Unknown_change other))
    | Some _ | None -> Error (`Event (Missing "tag"))
  in
  Ok { id; conversation; stamp; author; change }
