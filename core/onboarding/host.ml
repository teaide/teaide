open Jsonkit.Primitives

module Seen = Map.Make (String)

type t = {
  log : Log.t;
  session : Protocol.session_id;
  hub : Integration.Hub.t;
  profile : Profile.t;
  folder : string;
  owner : Chat.Author.t;
  store : Work.Store.t;
  mutable org : Org.t;
  mutable imports : float Seen.t;
  changed : unit Lwt_condition.t;
}

let millis () = Instant.to_ms (Instant.now ())
let append t body = ignore (Log.append t.log ~session:t.session body)

let import t =
  let inbox = Filename.concat t.folder "imports" in
  let changed path =
    match Unix.stat path with
    | exception Unix.Unix_error _ -> None
    | { st_mtime; _ } when Seen.find_opt path t.imports = Some st_mtime -> None
    | { st_mtime; _ } -> Some st_mtime
  in
  let listed folder = match Sys.readdir folder with names -> List.sort String.compare (Array.to_list names) | exception Sys_error _ -> [] in
  let jira =
    List.filter_map
      (fun name ->
        let path = List.fold_left Filename.concat inbox [ "jira"; name ] in
        Option.bind (if Filename.extension name = ".json" then changed path else None) (fun stamp ->
          t.imports <- Seen.add path stamp t.imports;
          match Yojson.Safe.from_file path with
          | exception (Sys_error _ | Yojson.Json_error _) -> None
          | json -> (
              match Work.Jira.import json with
              | Error (`Jira (Work.Jira.Not_an_export _)) -> None
              | Ok imported -> (
                  match Work.Ledger.unknown (Work.Store.ledger t.store) imported.events with
                  | [] -> None
                  | events ->
                      Result.fold ~error:(fun (`Store _) -> None)
                        ~ok:(fun () -> Some (Protocol.Work_imported { source = "jira"; path = "imports/jira/" ^ name; objects = imported.issues; links = imported.links }))
                        (Work.Store.record t.store events)))))
      (listed (Filename.concat inbox "jira"))
  in
  let notion =
    List.filter_map
      (fun name ->
        let root = List.fold_left Filename.concat inbox [ "notion"; name ] in
        let rec files relative =
          List.concat_map
            (fun entry ->
              let inner = if relative = "" then entry else Filename.concat relative entry in
              let path = Filename.concat root inner in
              if Sys.is_directory path then files inner
              else match In_channel.with_open_bin path In_channel.input_all with text -> [ (inner, text) ] | exception Sys_error _ -> [])
            (listed (Filename.concat root relative))
        in
        let latest = List.fold_left (fun latest (inner, _) -> max latest (try (Unix.stat (Filename.concat root inner)).st_mtime with Unix.Unix_error _ -> 0.)) 0. in
        if not (Sys.file_exists root && Sys.is_directory root) then None
        else
          let found = files "" in
          let stamp = latest found in
          if Seen.find_opt root t.imports = Some stamp then None
          else (
            t.imports <- Seen.add root stamp t.imports;
            match Work.Notion.import found with
            | Error (`Notion Work.Notion.No_pages) -> None
            | Ok pages -> (
                let docs = Filename.concat t.folder "docs" in
                (try Unix.mkdir docs 0o755 with Unix.Unix_error _ -> ());
                let written =
                  List.filter
                    (fun (page : Work.Notion.page) ->
                      let path = Filename.concat docs page.path in
                      (not (Sys.file_exists path))
                      && (match Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel page.markdown) with () -> true | exception Sys_error _ -> false))
                    pages
                in
                let links =
                  List.fold_left
                    (fun count (page : Work.Notion.page) ->
                      count + List.length (List.filter (fun (other : Work.Notion.page) -> other.id <> page.id && List.exists (fun line -> List.exists (fun piece -> String.starts_with ~prefix:(other.path ^ ")") piece) (String.split_on_char '(' line)) (String.split_on_char '\n' page.markdown)) pages))
                    0 pages
                in
                match written with
                | [] -> None
                | _ :: _ -> Some (Protocol.Work_imported { source = "notion"; path = "imports/notion/" ^ name; objects = List.length written; links }))))
      (List.filter (fun name -> Sys.is_directory (List.fold_left Filename.concat inbox [ "notion"; name ])) (listed (Filename.concat inbox "notion")))
  in
  List.iter (append t) (jira @ notion);
  match jira @ notion with [] -> () | _ :: _ -> Lwt_condition.broadcast t.changed ()

let reconcile t =
  let person = t.profile.person in
  let logged = Log.since t.log 0 in
  let marked pick = List.filter_map (fun (event : Protocol.event) -> pick event.body) logged in
  let requested = marked (function Protocol.Access_requested { access = Access_id id; _ } -> Some id | _ -> None) in
  let asked = marked (function Protocol.Access_asked { access = Access_id id; _ } -> Some id | _ -> None) in
  let settled = marked (function Protocol.Access_granted { access = Access_id id; _ } | Access_denied { access = Access_id id; _ } -> Some id | _ -> None) in
  let requests = Access.read ~folder:(Filename.concat t.folder "access") in
  let bodies =
    List.concat_map
      (fun (request : Access.request) ->
        let id = Chat.Ulid.to_string request.id in
        let access = Protocol.Access_id id in
        let mine = request.person = person in
        let approves = Option.is_some (Org.approver t.org ~person ~capability:request.capability) in
        let opening =
          match (mine, approves, List.mem id requested, List.mem id asked) with
          | true, _, false, _ ->
              let approvers = Option.fold ~none:[] ~some:(fun (found : Org.capability) -> List.map (Org.name t.org) found.approvers) (Org.capability t.org request.capability) in
              [ Protocol.Access_requested { access; capability = request.capability; reason = request.reason; approvers } ]
          | false, true, _, false ->
              [ Protocol.Access_asked { access; person = request.person; name = Org.name t.org request.person; capability = request.capability; reason = request.reason } ]
          | _ -> []
        in
        let closing =
          match (request.state, List.mem id settled, mine || approves) with
          | Waiting, _, _ | _, true, _ | _, _, false -> []
          | Granted { by }, false, true ->
              (if mine then
                 Option.iter
                   (fun (capability : Org.capability) ->
                     Lwt.async (fun () -> Lwt.map ignore (Integration.Hub.choose t.hub ~integration:capability.capability (match capability.side with Demo -> `Demo | Live -> `Live))))
                   (Org.capability t.org request.capability));
              [ Protocol.Access_granted { access; by = Org.name t.org by } ]
          | Refused { by; note }, false, true -> [ Protocol.Access_denied { access; by = Org.name t.org by; note } ]
        in
        opening @ closing)
      requests
  in
  List.iter (append t) bodies;
  match bodies with [] -> () | _ :: _ -> Lwt_condition.broadcast t.changed ()

(** Why a tool did nothing, with what it names. *)
type refusal = {
  code : string;
  id : string option; [@option] [@drop_default]
  board : string option; [@option] [@drop_default]
  path : string option; [@option] [@drop_default]
  capability : string option; [@option] [@drop_default]
  by : string option; [@option] [@drop_default]
  report : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let refusal code = { code; id = None; board = None; path = None; capability = None; by = None; report = None }
let refused refusal = Error (refusal_to_json refusal :> Yojson.Safe.t)

type filtered = {
  label : string option; [@option] [@description "Only issues with this label, such as good-first-issue."]
  status : string option; [@option] [@description "Only issues in this status."]
  query : string option; [@option] [@description "Words the title holds."]
}
[@@deriving json, jsonschema]

type wanted = { id : Derived.Words.t [@description "The issue's id, or the key it kept from Jira (DREAM-12)."] } [@@deriving json, jsonschema]
type opened = { path : Derived.Words.t [@description "The doc's path under docs/, as docs lists it."] } [@@deriving json, jsonschema]

type filed = {
  title : Derived.Words.t; [@description "What the issue is about, in a line."]
  body : string option; [@option] [@description "Its description, in Markdown."]
  labels : string option; [@option] [@description "Labels, separated by commas."]
}
[@@deriving json, jsonschema]

type category =
  | To_do [@name "to_do"]
  | In_progress [@name "in_progress"]
  | Done [@name "done"]
[@@deriving json, jsonschema] [@@compact_variants]

type updated = {
  id : Derived.Words.t; [@description "The issue's id or key."]
  title : string option; [@option] [@description "The new title."]
  status : string option; [@option] [@description "The new status name."]
  category : category option; [@option] [@description "to_do, in_progress or done."]
  assignee : string option; [@option] [@description "Who works on it; an empty string unassigns it."]
}
[@@deriving json, jsonschema]

type commented = {
  id : Derived.Words.t; [@description "The issue's id or key."]
  text : Derived.Words.t; [@description "The comment, in Markdown."]
}
[@@deriving json, jsonschema]

type moved = {
  board : Derived.Words.t; [@description "The board's id."]
  issue : Derived.Words.t; [@description "The issue's id or key."]
  column : string option; [@option] [@description "The column's name."]
}
[@@deriving json, jsonschema]

type requested = {
  capability : Derived.Words.t; [@description "The capability, as people lists it."]
  reason : Derived.Words.t; [@description "Why the person needs it, in a sentence."]
}
[@@deriving json, jsonschema]

(** Where an imported object came from. *)
type origin = { source : string; key : string; url : string } [@@deriving to_json]

type issue_row = {
  id : string;
  key : string;
  title : string;
  status : string;
  category : string;
  assignee : string option;
  labels : string list;
  links : int;
  comments : int;
  url : string;
  origin : origin option;
}
[@@deriving to_json]

(** An issue as another one's link names it; one outside the organization has an address instead of an id. *)
type linked = {
  relation : string;
  id : string option;
  key : string;
  title : string option;
  url : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type remark = { author : string; text : string; time : int } [@@deriving to_json]

(** What one issue says beside its row. *)
type issue_page = { body : string; linked : linked list; thread : remark list } [@@deriving to_json]

type issues = { issues : issue_row list } [@@deriving to_json]
type card = { issue : string; key : string; title : string; column : string; assignee : string option } [@@deriving to_json]
type board = { id : string; title : string; columns : string list; origin : origin option; cards : card list } [@@deriving to_json]
type boards = { boards : board list } [@@deriving to_json]

type doc = {
  path : string;
  title : string;
  origin : origin option;
  markdown : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type docs = { docs : doc list } [@@deriving to_json]

(** The object a change was written to, and how many of its fields changed when that can be none. *)
type written = { id : string; changed : int option [@option] [@drop_default] } [@@deriving to_json]

type placed = { board : string } [@@deriving to_json]

let work_tools t =
  let ledger () = Work.Store.ledger t.store in
  let issues () = Work.Ledger.issues (ledger ()) in
  let ulid id = Chat.Ulid.to_string id in
  let find id = List.find_opt (fun (issue : Work.Issue.t) -> ulid issue.id = id || Work.Issue.handle issue = id) (issues ()) in
  let docs_folder = Filename.concat t.folder "docs" in
  let docs () =
    List.filter_map
      (fun name ->
        if Filename.extension name <> ".md" then None
        else match In_channel.with_open_bin (Filename.concat docs_folder name) In_channel.input_all with text -> Some (Work.Doc.of_markdown ~path:name text) | exception Sys_error _ -> None)
      (match Sys.readdir docs_folder with names -> List.sort String.compare (Array.to_list names) | exception Sys_error _ -> [])
  in
  let origin = Option.map (fun (origin : Work.Event.origin) -> { source = Work.Event.source_to_string origin.source; key = origin.key; url = origin.url }) in
  let row (issue : Work.Issue.t) : issue_row =
    {
      id = ulid issue.id;
      key = Work.Issue.handle issue;
      title = issue.title;
      status = issue.status.name;
      category = Work.Event.category_to_string issue.status.category;
      assignee = issue.assignee;
      labels = issue.labels;
      links = List.length issue.links;
      comments = List.length issue.comments;
      url = Option.fold ~none:("teaide:issue/" ^ ulid issue.id) ~some:(fun (origin : Work.Event.origin) -> origin.url) issue.origin;
      origin = origin issue.origin;
    }
  in
  let page (issue : Work.Issue.t) =
    let relation (link : Work.Issue.link) =
      match (link.relation, link.direction) with
      | Blocks, Outward -> "blocks"
      | Blocks, Inward -> "is blocked by"
      | Relates, _ -> "relates to"
      | Duplicates, Outward -> "duplicates"
      | Duplicates, Inward -> "is duplicated by"
      | Clones, Outward -> "clones"
      | Clones, Inward -> "is cloned by"
      | Child_of, Outward -> "is a child of"
      | Child_of, Inward -> "is the parent of"
      | Named name, Outward -> name
      | Named name, Inward -> name ^ " (inward)"
    in
    let named relation (found : Work.Issue.t) = { relation; id = Some (ulid found.id); key = Work.Issue.handle found; title = Some found.title; url = None } in
    let forward (link : Work.Issue.link) =
      match link.target with
      | Native id ->
          Option.fold
            ~none:{ relation = relation link; id = Some (ulid id); key = "teaide:issue/" ^ ulid id; title = None; url = None }
            ~some:(named (relation link)) (find (ulid id))
      | Foreign origin -> { relation = relation link; id = None; key = origin.key; title = None; url = Some origin.url }
    in
    let backward (other : Work.Issue.t) =
      List.filter_map
        (fun (link : Work.Issue.link) ->
          match link.target with
          | Native id when id = issue.id && other.id <> issue.id ->
              Some (named (relation { link with direction = (match link.direction with Outward -> Inward | Inward -> Outward) }) other)
          | Native _ | Foreign _ -> None)
        other.links
    in
    {
      body = issue.body;
      linked = List.map forward issue.links @ List.concat_map backward (issues ());
      thread =
        List.map
          (fun (comment : Work.Issue.comment) ->
            { author = (match comment.author with Person { name; _ } -> name | Assistant { model } -> model); text = comment.text; time = comment.stamp.time })
          issue.comments;
    }
  in
  let record ~(written : Yojson.Basic.t) changes =
    Lwt.return
      (Result.fold
         ~ok:(fun () ->
           Lwt_condition.broadcast t.changed ();
           Ok (written :> Yojson.Safe.t))
         ~error:(fun (`Store (Work.Store.Unwritable { path; report })) -> refused { (refusal "unwritable") with path = Some path; report = Some report })
         (Work.Store.record t.store
            (List.map (fun (subject, change) -> ({ id = Chat.Ulid.fresh ~time:(millis ()); subject; stamp = Work.Store.stamp t.store; author = t.owner; change } : Work.Event.t)) changes)))
  in
  let known id found =
    Option.fold ~none:(Lwt.return (refused { (refusal "unknown_issue") with id = Some (Derived.Words.said id) })) ~some:found (find (Derived.Words.said id))
  in
  let listing ({ label; status; query } : filtered) ~given:_ =
    let contains haystack needle =
      let hay = String.length haystack and size = String.length needle in
      let rec at index = index + size <= hay && (String.sub haystack index size = needle || at (index + 1)) in
      at 0
    in
    let words = Option.fold ~none:[] ~some:(fun query -> String.split_on_char ' ' (String.lowercase_ascii query)) (Derived.Words.spoken query) in
    Lwt.return_ok
      (issues_to_json
         {
           issues =
             List.map row
               (List.filter
                  (fun (issue : Work.Issue.t) ->
                    Option.fold ~none:true ~some:(fun label -> List.mem label issue.labels) (Derived.Words.spoken label)
                    && Option.fold ~none:true ~some:(fun status -> String.lowercase_ascii status = String.lowercase_ascii issue.status.name) (Derived.Words.spoken status)
                    && List.for_all (fun word -> word = "" || contains (String.lowercase_ascii issue.title) word) words)
                  (List.sort (fun (one : Work.Issue.t) (other : Work.Issue.t) -> Chat.Stamp.compare other.created one.created) (issues ())));
         }
        :> Yojson.Safe.t)
  in
  let opening ({ id } : wanted) ~given:_ =
    known id (fun issue ->
        Lwt.return_ok (Derived.Object.join (issue_row_to_json (row issue)) (issue_page_to_json (page issue)) :> Yojson.Safe.t))
  in
  let boarding () ~given:_ =
    let card (id, column) =
      Option.map
        (fun (issue : Work.Issue.t) -> { issue = ulid id; key = Work.Issue.handle issue; title = issue.title; column; assignee = issue.assignee })
        (find (ulid id))
    in
    Lwt.return_ok
      (boards_to_json
         {
           boards =
             List.map
               (fun (board : Work.Board.t) ->
                 { id = ulid board.id; title = board.title; columns = board.columns; origin = origin board.origin; cards = List.filter_map card board.cards })
               (Work.Ledger.boards (ledger ()));
         }
        :> Yojson.Safe.t)
  in
  let documented () ~given:_ =
    Lwt.return_ok
      (docs_to_json { docs = List.map (fun (doc : Work.Doc.t) -> { path = doc.path; title = doc.title; origin = origin doc.origin; markdown = None }) (docs ()) }
        :> Yojson.Safe.t)
  in
  let reading ({ path } : opened) ~given:_ =
    Lwt.return
      (Option.fold
         ~none:(refused { (refusal "unknown_doc") with path = Some (Derived.Words.said path) })
         ~some:(fun (doc : Work.Doc.t) ->
           Ok (doc_to_json { path = doc.path; title = doc.title; origin = origin doc.origin; markdown = Some doc.body } :> Yojson.Safe.t))
         (List.find_opt (fun (doc : Work.Doc.t) -> doc.path = Derived.Words.said path) (docs ())))
  in
  let filing ({ title; body; labels } : filed) ~given:_ =
    let subject = Chat.Ulid.fresh ~time:(millis ()) in
    let labels = List.filter (fun label -> label <> "") (List.map String.trim (String.split_on_char ',' (Option.value ~default:"" labels))) in
    record
      ~written:(written_to_json { id = ulid subject; changed = None })
      [
        (subject, Work.Event.Created Issue);
        (subject, Set (Title (Derived.Words.said title)));
        (subject, Set (Body (Option.value ~default:"" (Derived.Words.spoken body))));
        (subject, Set (Labels labels));
      ]
  in
  let updating ({ id; title; status; category; assignee } : updated) ~given:_ =
    let category = match category with None | Some To_do -> Work.Event.To_do | Some In_progress -> In_progress | Some Done -> Done in
    known id (fun issue ->
        let changes =
          List.filter_map
            (Option.map (fun field -> (issue.id, Work.Event.Set field)))
            [
              Option.map (fun title -> Work.Event.Title title) (Derived.Words.spoken title);
              Option.map (fun name -> Work.Event.Status { name; category }) (Derived.Words.spoken status);
              Option.map (fun assignee -> Work.Event.Assignee (Derived.Words.spoken (Some assignee))) assignee;
            ]
        in
        record ~written:(written_to_json { id = ulid issue.id; changed = Some (List.length changes) }) changes)
  in
  let commenting ({ id; text } : commented) ~given:_ =
    known id (fun issue -> record ~written:(written_to_json { id = ulid issue.id; changed = None }) [ (issue.id, Commented (Derived.Words.said text)) ])
  in
  let moving ({ board; issue; column } : moved) ~given:_ =
    let board = Derived.Words.said board in
    known issue (fun issue ->
        Option.fold
          ~none:(Lwt.return (refused { (refusal "unknown_board") with board = Some board }))
          ~some:(fun (found : Work.Board.t) ->
            record ~written:(placed_to_json { board }) [ (found.id, Set (Card { issue = issue.id; column = Derived.Words.spoken column })) ])
          (List.find_opt (fun (found : Work.Board.t) -> ulid found.id = board) (Work.Ledger.boards (ledger ()))))
  in
  [
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"issues"
      ~about:"The organization's native issues (imported from Jira or made here), newest first; filter by label, status name or words of the title." Reads
      { schema = filtered_jsonschema; of_json = filtered_of_json }
      listing;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"issue"
      ~about:
        "One issue with its description, its links both ways (each with the linked issue's key and title, or the Jira address of one outside the organization) and its comments."
      Reads
      { schema = wanted_jsonschema; of_json = wanted_of_json }
      opening;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"boards" ~about:"The organization's boards: their columns and each card's issue." Reads Derived.nothing boarding;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"docs"
      ~about:"The organization's docs: Markdown under docs/ of its workspace, each with its title and the page it was imported from." Reads Derived.nothing
      documented;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"doc" ~about:"One doc's Markdown (without its front matter); a ```widget Name fence in it draws that widget in place." Reads
      { schema = opened_jsonschema; of_json = opened_of_json }
      reading;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"create_issue" ~about:"Files a native issue in the organization's workspace." Changes
      { schema = filed_jsonschema; of_json = filed_of_json }
      filing;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"update_issue"
      ~about:"Changes an issue's title, status (by name, with its category: to_do, in_progress or done) or assignee." Changes
      { schema = updated_jsonschema; of_json = updated_of_json }
      updating;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"comment" ~about:"Comments on an issue." Changes { schema = commented_jsonschema; of_json = commented_of_json } commenting;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"move_card" ~about:"Moves an issue's card to a column of a board (no column takes it off the board)." Changes
      { schema = moved_jsonschema; of_json = moved_of_json }
      moving;
  ]

type hire = { person : string; name : string; seconds : float } [@@deriving to_json]

(** What [progress] says beside the person's steps. *)
type standing = { name : string; role : string; team : string; hires : hire list; median_seconds : float option } [@@deriving to_json]

type member = { handle : string; name : string; email : string; team : string; title : string } [@@deriving to_json]
type capability = { capability : string; title : string; approvers : string list; granted : string option } [@@deriving to_json]
type people = { you : string; members : member list; capabilities : capability list } [@@deriving to_json]
type state = Waiting [@name "waiting"] | Granted [@name "granted"] | Denied [@name "denied"] [@@deriving to_json] [@@compact_variants]

type access = { access : string; capability : string; reason : string; state : state; by : string option; note : string option } [@@deriving to_json]
type accesses = { requests : access list } [@@deriving to_json]
type asked = { access : string; approvers : string list; state : state } [@@deriving to_json]

let onboarding_tools t =
  let person = t.profile.person in
  let access_folder = Filename.concat t.folder "access" in
  let mine () = List.filter (fun (request : Access.request) -> request.person = person) (Access.read ~folder:access_folder) in
  let progressing () ~given:_ =
    let hires = Progress.team ~folder:(Filename.concat t.folder "onboarding") in
    let times = List.sort Float.compare (List.map (fun (_, _, seconds) -> seconds) hires) in
    let count = List.length times in
    Lwt.return_ok
      (Derived.Object.join
          (Progress.to_json (Progress.of_events ~person (Log.since t.log 0)))
          (standing_to_json
                 {
                   name = Org.name t.org person;
                   role = t.profile.role;
                   team = t.profile.team;
                   hires = List.map (fun (person, name, seconds) -> { person; name; seconds }) hires;
                   median_seconds =
                     (match times with
                     | [] -> None
                     | _ :: _ when count mod 2 = 1 -> Some (List.nth times (count / 2))
                     | _ :: _ -> Some ((List.nth times ((count / 2) - 1) +. List.nth times (count / 2)) /. 2.));
                 })
        :> Yojson.Safe.t)
  in
  let peopled () ~given:_ =
    Lwt.return_ok
      (people_to_json
         {
           you = person;
           members =
             List.map
               (fun (member : Org.member) -> { handle = member.handle; name = member.name; email = member.email; team = member.team; title = member.title })
               t.org.members;
           capabilities =
             List.map
               (fun (found : Org.capability) ->
                 {
                   capability = found.capability;
                   title = found.title;
                   approvers = List.map (Org.name t.org) found.approvers;
                   granted = Option.map (fun (grant : Org.grant) -> Org.name t.org grant.by) (Org.granted t.org ~person ~capability:found.capability);
                 })
               t.org.capabilities;
         }
        :> Yojson.Safe.t)
  in
  let accessing () ~given:_ =
    Lwt.return_ok
      (accesses_to_json
         {
           requests =
             List.map
               (fun (request : Access.request) ->
                 let state, by, note =
                   match request.state with
                   | Waiting -> (Waiting, None, None)
                   | Granted { by } -> (Granted, Some (Org.name t.org by), None)
                   | Refused { by; note } -> (Denied, Some (Org.name t.org by), Some note)
                 in
                 { access = Chat.Ulid.to_string request.id; capability = request.capability; reason = request.reason; state; by; note })
               (mine ());
         }
        :> Yojson.Safe.t)
  in
  let requesting ({ capability; reason } : requested) ~given:_ =
    let capability = Derived.Words.said capability and reason = Derived.Words.said reason in
    Lwt.return
      (match (Org.capability t.org capability, Org.granted t.org ~person ~capability) with
      | None, _ -> refused { (refusal "unknown_capability") with capability = Some capability }
      | Some _, Some grant -> refused { (refusal "already_granted") with capability = Some capability; by = Some (Org.name t.org grant.by) }
      | Some found, None -> (
          let waiting id = Ok (asked_to_json { access = Chat.Ulid.to_string id; approvers = List.map (Org.name t.org) found.approvers; state = Waiting } :> Yojson.Safe.t) in
          match List.find_opt (fun (request : Access.request) -> request.capability = capability && request.state = Waiting) (mine ()) with
          | Some open_ -> waiting open_.id
          | None -> (
              let request = Chat.Ulid.fresh ~time:(millis ()) in
              let stamp = Option.get (Chat.Stamp.make ~time:(millis ()) ~count:0) in
              match Access.append ~folder:access_folder { id = request; request; stamp; change = Requested { person; capability; reason } } with
              | Error (`Access (Access.Unwritable { path; report })) -> refused { (refusal "unwritable") with path = Some path; report = Some report }
              | Error (`Access (Access.Unreadable _)) -> refused { (refusal "unwritable") with path = Some access_folder }
              | Ok () ->
                  reconcile t;
                  waiting request)))
  in
  [
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"progress"
      ~about:
        "The person's way in, from the journal: when they joined, toured the codebase, had a question answered, were granted access, started a goal, accepted a change and saw it merged; their time from joining to the first merged change, and the team's."
      Reads Derived.nothing progressing;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"people"
      ~about:"The organization's people (handle, name, team, title), who approves each capability, and who this person is." Reads Derived.nothing peopled;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"access" ~about:"This person's access requests and where each stands (waiting, granted or denied, by whom)." Reads
      Derived.nothing accessing;
    Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"request_access"
      ~about:
        "Asks the organization's approvers of a capability (an integration such as sentry) for access to it. The request waits in each approver's review queue; nothing changes until one of them allows it, which turns the integration on for this person. Answers {access, approvers}, or the open request for it."
      Reads
      { schema = requested_jsonschema; of_json = requested_of_json }
      requesting;
  ]

let start log ~session ~config ~owner hub =
  Result.bind (Profile.read ~config) (fun profile ->
      let folder = Filename.concat config "org" in
      let t =
        {
          log;
          session;
          hub;
          profile;
          folder;
          owner;
          store = Work.Store.open_ ~folder:(Filename.concat folder "work");
          org = Org.read ~folder;
          imports = Seen.empty;
          changed = Lwt_condition.create ();
        }
      in
      (match List.exists (fun (event : Protocol.event) -> match event.body with Member_joined joined -> joined.person = profile.person | _ -> false) (Log.since log 0) with
      | true -> ()
      | false -> append t (Member_joined { person = profile.person; name = Org.name t.org profile.person; role = profile.role; team = profile.team }));
      import t;
      reconcile t;
      let changed () = Lwt.pick [ Lwt_condition.wait t.changed; Lwt.map ignore (Log.after log (Log.last log)) ] in
      Result.bind
        (Integration.Hub.host hub ~name:"work" ~title:"Work" ~category:"TeaIDE" ~changed (work_tools t))
        (fun () -> Result.map (fun () -> t) (Integration.Hub.host hub ~name:"onboarding" ~title:"Onboarding" ~category:"TeaIDE" ~changed (onboarding_tools t))))

let rec run t =
  Lwt.bind (Duration.sleep (Duration.of_seconds 2.)) (fun () ->
      t.org <- Org.read ~folder:t.folder;
      (match Work.Store.refresh t.store with [] -> () | _ :: _ -> Lwt_condition.broadcast t.changed ());
      import t;
      reconcile t;
      ignore (Progress.record ~folder:(Filename.concat t.folder "onboarding") ~name:(Org.name t.org t.profile.person) (Progress.of_events ~person:t.profile.person (Log.since t.log 0)));
      run t)

let answer t ~by:person ~access:(Protocol.Access_id id as access) answer ~note =
  match List.find_opt (fun (request : Access.request) -> Chat.Ulid.to_string request.id = id) (Access.read ~folder:(Filename.concat t.folder "access")) with
  | None -> Error (Protocol.Access_not_found { access })
  | Some { state = Granted _ | Refused _; _ } -> Error (Protocol.Access_settled { access })
  | Some request -> (
      match Org.approver t.org ~person ~capability:request.capability with
      | None -> Error (Protocol.Not_an_approver { capability = request.capability })
      | Some approver -> (
          let by = Org.approving approver in
          let change : Access.change = match answer with Protocol.Allow_access -> Allowed { by } | Deny_access -> Denied { by; note } in
          let event : Access.event = { id = Chat.Ulid.fresh ~time:(millis ()); request = request.id; stamp = Option.get (Chat.Stamp.make ~time:(millis ()) ~count:1); change } in
          let granted () =
            match answer with
            | Protocol.Allow_access -> Result.map (fun org -> t.org <- org) (Org.grant t.org approver ~person:request.person ~access:id)
            | Deny_access -> Ok ()
          in
          match Result.bind (Access.append ~folder:(Filename.concat t.folder "access") event) granted with
          | Error (`Access (Access.Unwritable { path; report })) | Error (`Org (Org.Unwritable { path; report })) -> Error (Protocol.Access_unwritten { path; report })
          | Error (`Access (Access.Unreadable _)) -> Error (Protocol.Access_unwritten { path = t.folder; report = "unreadable" })
          | Ok () ->
              append t
                (match answer with
                | Allow_access -> Access_granted { access; by = Org.name t.org by }
                | Deny_access -> Access_denied { access; by = Org.name t.org by; note });
              Lwt_condition.broadcast t.changed ();
              Ok ()))
