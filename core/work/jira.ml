type error = Not_an_export of string
type imported = { events : Event.t list; issues : int; links : int; skipped : string list }

let derived ~time seed =
  Chat.Ulid.make ~time:(max 0 time) ~entropy:(Digestif.SHA256.to_raw_string (Digestif.SHA256.digest_string ("teaide-import/jira/" ^ seed)))

let subject ~site key = derived ~time:0 (site ^ "/issue/" ^ key)

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type node = {
    kind : string option; [@key "type"] [@option]
    text : string option; [@option]
    content : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]

  type named = { name : string option [@option] } [@@deriving of_json]
  type keyed = { key : string option [@option] } [@@deriving of_json]
  type person = { display_name : string option [@key "displayName"] [@option] } [@@deriving of_json]
  type status = { name : string option; [@option] category : keyed option [@key "statusCategory"] [@option] } [@@deriving of_json]

  type link = {
    kind : named option; [@key "type"] [@option]
    outward : keyed option; [@key "outwardIssue"] [@option]
    inward : keyed option; [@key "inwardIssue"] [@option]
  }
  [@@deriving of_json]

  type comment = {
    body : Derived.Foreign.t option; [@option]
    created : string option; [@option]
    author : person option; [@option]
  }
  [@@deriving of_json]

  type discussion = { comments : comment list option [@option] } [@@deriving of_json]

  type fields = {
    summary : string option; [@option]
    created : string option; [@option]
    updated : string option; [@option]
    description : Derived.Foreign.t option; [@option]
    status : status option; [@option]
    assignee : person option; [@option]
    labels : string list option; [@option]
    parent : keyed option; [@option]
    links : link list option; [@key "issuelinks"] [@option]
    discussion : discussion option; [@key "comment"] [@option]
    project : named option; [@option]
  }
  [@@deriving of_json]

  type issue = { key : string option; [@option] self : string option; [@option] fields : fields option [@option] } [@@deriving of_json]
  type export = { issues : Derived.Foreign.t list option [@option] } [@@deriving of_json]
end

let import json =
  let default_text value = Option.value ~default:"" value in
  let items values = Option.value ~default:[] values in
  let field value project = Option.bind value project in
  let millis value =
    let digits from length = Option.bind (if String.length value >= from + length then Some (String.sub value from length) else None) int_of_string_opt in
    match (digits 0 4, digits 5 2, digits 8 2, digits 11 2, digits 14 2, digits 17 2) with
    | Some year, Some month, Some day, Some hour, Some minute, Some second ->
        let shifted = if month <= 2 then year - 1 else year in
        let era = (if shifted >= 0 then shifted else shifted - 399) / 400 in
        let of_era = shifted - (era * 400) in
        let of_year = ((153 * (month + if month > 2 then -3 else 9)) + 2) / 5 + day - 1 in
        let of_cycle = (of_era * 365) + (of_era / 4) - (of_era / 100) + of_year in
        let days = (era * 146097) + of_cycle - 719468 in
        let zone =
          let rest = String.sub value 19 (String.length value - 19) in
          let rest = if String.length rest > 0 && rest.[0] = '.' then String.sub rest 4 (max 0 (String.length rest - 4)) else rest in
          let rest = String.concat "" (String.split_on_char ':' rest) in
          match (String.length rest, if rest = "" then ' ' else rest.[0]) with
          | 5, ('+' | '-' as sign) ->
              Option.fold ~none:0
                ~some:(fun offset -> (if sign = '-' then -1 else 1) * (((offset / 100) * 3600) + (offset mod 100 * 60)))
                (int_of_string_opt (String.sub rest 1 4))
          | _ -> 0
        in
        Duration.to_ms (Duration.of_seconds (float_of_int (((days * 86400) + (hour * 3600) + (minute * 60) + second) - zone)))
    | _ -> 0
  in
  let rec plain value =
    match Derived.Foreign.given value with
    | `String value -> value
    | _ -> (
        match Derived.Foreign.read Wire.node_of_json value with
        | Ok { kind = Some "text"; text; _ } -> default_text text
        | Ok { kind = Some "hardBreak"; _ } -> "\n"
        | Ok { kind = Some ("paragraph" | "heading"); content = Some children; _ } -> String.concat "" (List.map plain children)
        | Ok { kind = Some "listItem"; content = Some children; _ } -> "- " ^ String.concat "" (List.map plain children)
        | Ok { content = Some children; _ } -> String.concat "\n\n" (List.filter (fun part -> part <> "") (List.map plain children))
        | Ok _ | Error _ -> "")
  in
  let plain_field value = Option.fold ~none:"" ~some:plain value in
  match Derived.read Wire.export_of_json json with
  | Ok { issues = Some found } -> (
      let complete, skipped =
        List.partition_map
          (fun value ->
            match Derived.Foreign.read Wire.issue_of_json value with
            | Ok { key = Some key; self; fields = Some ({ summary = Some _; _ } as fields) } -> Left (key, (self, fields))
            | Ok _ | Error _ -> Right (Yojson.Safe.to_string (Derived.Foreign.given value)))
          found
      in
      match complete with
      | [] when found <> [] -> Error (`Jira (Not_an_export "no issue has both a key and a summary"))
      | _ ->
          let site =
            Option.value ~default:"https://jira.invalid"
              (List.find_map
                 (fun (_, (self, _)) ->
                   Option.bind self (fun self ->
                       Option.map (fun found -> String.sub self 0 found) (if String.length self > 8 then String.index_from_opt self 8 '/' else None)))
                 complete)
          in
          let importer = Chat.Author.person ~key:("jira:" ^ site) ~name:"Jira import" ~colour:"blue" in
          let origin key : Event.origin = { source = Jira; key; url = site ^ "/browse/" ^ key } in
          let exported key = List.mem_assoc key complete in
          let target key : Event.target = if exported key then Native (subject ~site key) else Foreign (origin key) in
          let stamp time count = Option.get (Chat.Stamp.make ~time:(max 0 time) ~count) in
          let event ~subject:about ~seed ~time ~count ?(author = importer) change : Event.t =
            let written = Event.to_json { id = about; subject = about; stamp = stamp 0 0; author; change } in
            { id = derived ~time (seed ^ "/" ^ Yojson.Safe.to_string (Older.before Older.work_event written));
              subject = about; stamp = stamp time count; author; change }
          in
          let relation name : Event.relation =
            match String.lowercase_ascii name with
            | "blocks" -> Blocks
            | "relates" -> Relates
            | "duplicate" | "duplicates" -> Duplicates
            | "cloners" | "clones" -> Clones
            | _ -> Named name
          in
          let per_issue (key, (_, (fields : Wire.fields))) =
            let id = subject ~site key in
            let created = millis (default_text fields.created) in
            let updated = max created (millis (default_text fields.updated)) in
            let seed = site ^ "/" ^ key in
            let status : Event.status =
              {
                name = Option.value ~default:"To Do" (field fields.status (fun status -> status.name));
                category = Event.category_of_string (Option.value ~default:"new" (field fields.status (fun status -> field status.category (fun category -> category.key))));
              }
            in
            let registers =
              [
                Event.Created Issue;
                Imported (origin key);
                Set (Title (default_text fields.summary));
                Set (Body (plain_field fields.description));
                Set (Status status);
                Set (Assignee (field fields.assignee (fun person -> person.display_name)));
                Set (Labels (items fields.labels));
              ]
            in
            let own =
              List.mapi (fun count change -> event ~subject:id ~seed ~time:(if count < 2 then created else updated) ~count change) registers
            in
            let parent =
              Option.fold ~none:[]
                ~some:(fun parent -> [ event ~subject:id ~seed ~time:created ~count:10 (Linked { relation = Child_of; direction = Outward; target = target parent }) ])
                (field fields.parent (fun parent -> parent.key))
            in
            let links =
              List.filter_map
                (fun (link : Wire.link) ->
                  let kind = relation (Option.value ~default:"Relates" (field link.kind (fun kind -> kind.name))) in
                  match (field link.outward (fun issue -> issue.key), field link.inward (fun issue -> issue.key)) with
                  | Some other, _ when exported other ->
                      Some (`Native, event ~subject:id ~seed:(site ^ "/link/" ^ key ^ "/" ^ other) ~time:created ~count:20 (Linked { relation = kind; direction = Outward; target = target other }))
                  | Some other, _ -> Some (`Foreign, event ~subject:id ~seed ~time:created ~count:20 (Linked { relation = kind; direction = Outward; target = target other }))
                  | None, Some other when exported other ->
                      let _, other_fields = List.assoc other complete in
                      let other_created = millis (default_text other_fields.created) in
                      Some
                        ( `Native,
                          event ~subject:(subject ~site other) ~seed:(site ^ "/link/" ^ other ^ "/" ^ key) ~time:other_created ~count:20
                            (Linked { relation = kind; direction = Outward; target = Native id }) )
                  | None, Some other -> Some (`Foreign, event ~subject:id ~seed ~time:created ~count:20 (Linked { relation = kind; direction = Inward; target = target other }))
                  | None, None -> None)
                (items fields.links)
            in
            let comments =
              List.filter_map
                (fun (comment : Wire.comment) ->
                  Option.map
                    (fun name ->
                      event ~subject:id ~seed ~time:(millis (default_text comment.created)) ~count:30
                        ~author:(Chat.Author.person ~key:("jira:" ^ site ^ ":" ^ name) ~name ~colour:"blue")
                        (Commented (plain_field comment.body)))
                    (field comment.author (fun person -> person.display_name)))
                (items (field fields.discussion (fun discussion -> discussion.comments)))
            in
            (own @ parent @ List.map snd links @ comments, List.filter_map (function `Native, (link : Event.t) -> Some link.id | `Foreign, _ -> None) links, (key, fields, status))
          in
          let each = List.map per_issue complete in
          let boards =
            let projects = List.sort_uniq compare (List.map (fun (key, _) -> List.hd (String.split_on_char '-' key)) complete) in
            List.concat_map
              (fun project ->
                let mine = List.filter_map (fun (_, _, (key, fields, status)) -> if List.hd (String.split_on_char '-' key) = project then Some (key, fields, status) else None) each in
                let id = derived ~time:0 (site ^ "/board/" ^ project) in
                let seed = site ^ "/board/" ^ project in
                let name = Option.value ~default:(project ^ " board") (List.find_map (fun (_, (fields : Wire.fields), _) -> field fields.project (fun project -> project.name)) mine) in
                let rank (status : Event.status) = match status.category with To_do -> 0 | In_progress -> 1 | Done -> 2 in
                let columns =
                  List.fold_left (fun kept (_, _, (status : Event.status)) -> if List.mem status.name kept then kept else kept @ [ status.name ]) []
                    (List.stable_sort (fun (_, _, one) (_, _, other) -> Int.compare (rank one) (rank other)) mine)
                in
                [
                  event ~subject:id ~seed ~time:0 ~count:0 (Created Board);
                  event ~subject:id ~seed ~time:0 ~count:1 (Imported { source = Jira; key = project; url = site ^ "/jira/software/projects/" ^ project ^ "/boards" });
                  event ~subject:id ~seed ~time:0 ~count:2 (Set (Title name));
                  event ~subject:id ~seed ~time:0 ~count:3 (Set (Columns columns));
                ]
                @ List.map (fun (key, _, (status : Event.status)) -> event ~subject:id ~seed ~time:0 ~count:4 (Set (Card { issue = subject ~site key; column = Some status.name }))) mine)
              projects
          in
          let events = List.concat_map (fun (events, _, _) -> events) each @ boards in
          let native = List.sort_uniq Chat.Ulid.compare (List.concat_map (fun (_, links, _) -> links) each) in
          Ok { events; issues = List.length complete; links = List.length native; skipped })
  | Ok _ | Error _ -> Error (`Jira (Not_an_export "no issues list"))
