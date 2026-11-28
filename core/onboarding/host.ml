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

let now () = Unix.gettimeofday ()
let millis () = int_of_float (now () *. 1000.)
let append t body = ignore (Log.append t.log ~session:t.session body)
let failed code fields = Error (`Assoc (("code", `String code) :: fields))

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


let schema properties required =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc (List.map (fun (name, kind, about) -> (name, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties));
      ("required", `List (List.map (fun name -> `String name) required));
    ]

let tool name about access properties required serve : Integration.Hub.served =
  { tool = { name; about; access; schema = schema properties required; answer = None }; serve = (fun arguments -> Lwt.return (serve arguments)) }

let text key arguments = match Yojson.Safe.Util.member key arguments with `String value when String.trim value <> "" -> Some (String.trim value) | _ -> None

let origin_json = Option.fold ~none:`Null ~some:(fun (origin : Work.Event.origin) -> `Assoc [ ("source", `String (Work.Event.source_to_string origin.source)); ("key", `String origin.key); ("url", `String origin.url) ])

let issue_json t (issue : Work.Issue.t) ~whole =
  let issues = Work.Ledger.issues (Work.Store.ledger t.store) in
  let ulid id = Chat.Ulid.to_string id in
  let row =
    [
      ("id", `String (ulid issue.id));
      ("key", `String (Work.Issue.handle issue));
      ("title", `String issue.title);
      ("status", `String issue.status.name);
      ("category", `String (Work.Event.category_to_string issue.status.category));
      ("assignee", Option.fold ~none:`Null ~some:(fun who -> `String who) issue.assignee);
      ("labels", `List (List.map (fun label -> `String label) issue.labels));
      ("links", `Int (List.length issue.links));
      ("comments", `Int (List.length issue.comments));
      ("url", `String (Option.fold ~none:("teaide:issue/" ^ ulid issue.id) ~some:(fun (origin : Work.Event.origin) -> origin.url) issue.origin));
      ("origin", origin_json issue.origin);
    ]
  in
  let relation (link : Work.Issue.link) =
    `String
      (match (link.relation, link.direction) with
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
      | Named name, Inward -> name ^ " (inward)")
  in
  let target (link : Work.Issue.link) =
    match link.target with
    | Native id ->
        Option.fold
          ~none:[ ("id", `String (ulid id)); ("key", `String ("teaide:issue/" ^ ulid id)); ("title", `Null) ]
          ~some:(fun (found : Work.Issue.t) -> [ ("id", `String (ulid id)); ("key", `String (Work.Issue.handle found)); ("title", `String found.title) ])
          (List.find_opt (fun (found : Work.Issue.t) -> found.id = id) issues)
    | Foreign origin -> [ ("id", `Null); ("key", `String origin.key); ("title", `Null); ("url", `String origin.url) ]
  in
  let backward =
    List.concat_map
      (fun (other : Work.Issue.t) ->
        List.filter_map
          (fun (link : Work.Issue.link) ->
            match link.target with
            | Native id when id = issue.id && other.id <> issue.id ->
                Some
                  (`Assoc
                     [
                       ("relation", relation { link with direction = (match link.direction with Outward -> Inward | Inward -> Outward) });
                       ("id", `String (ulid other.id));
                       ("key", `String (Work.Issue.handle other));
                       ("title", `String other.title);
                     ])
            | Native _ | Foreign _ -> None)
          other.links)
      issues
  in
  match whole with
  | `Row -> `Assoc row
  | `Whole ->
      `Assoc
        (row
        @ [
            ("body", `String issue.body);
            ("linked", `List (List.map (fun link -> `Assoc (("relation", relation link) :: target link)) issue.links @ backward));
            ( "thread",
              `List
                (List.map
                   (fun (comment : Work.Issue.comment) ->
                     `Assoc
                       [
                         ("author", `String (match comment.author with Person { name; _ } -> name | Assistant { model } -> model));
                         ("text", `String comment.text);
                         ("time", `Int comment.stamp.time);
                       ])
                   issue.comments) );
          ])

let work_tools t =
  let ledger () = Work.Store.ledger t.store in
  let issues () = Work.Ledger.issues (ledger ()) in
  let find id = List.find_opt (fun (issue : Work.Issue.t) -> Chat.Ulid.to_string issue.id = id || Work.Issue.handle issue = id) (issues ()) in
  let docs_folder = Filename.concat t.folder "docs" in
  let docs () =
    List.filter_map
      (fun name ->
        if Filename.extension name <> ".md" then None
        else match In_channel.with_open_bin (Filename.concat docs_folder name) In_channel.input_all with text -> Some (Work.Doc.of_markdown ~path:name text) | exception Sys_error _ -> None)
      (match Sys.readdir docs_folder with names -> List.sort String.compare (Array.to_list names) | exception Sys_error _ -> [])
  in
  let record changes =
    Result.fold
      ~ok:(fun () ->
        Lwt_condition.broadcast t.changed ();
        Ok ())
      ~error:(fun (`Store (Work.Store.Unwritable { path; report })) -> failed "unwritable" [ ("path", `String path); ("report", `String report) ])
      (Work.Store.record t.store
         (List.map (fun (subject, change) -> ({ id = Chat.Ulid.fresh ~time:(millis ()); subject; stamp = Work.Store.stamp t.store; author = t.owner; change } : Work.Event.t)) changes))
  in
  let known id found = Option.fold ~none:(failed "unknown_issue" [ ("id", `String id) ]) ~some:found (find id) in
  let needed key arguments found = Option.fold ~none:(failed "missing_argument" [ ("argument", `String key) ]) ~some:found (text key arguments) in
  let lower = String.lowercase_ascii in
  let contains haystack needle =
    let hay = String.length haystack and size = String.length needle in
    let rec at index = index + size <= hay && (String.sub haystack index size = needle || at (index + 1)) in
    at 0
  in
  [
    tool "issues" "The organization's native issues (imported from Jira or made here), newest first; filter by label, status name or words of the title."
      Reads
      [ ("label", "string", "Only issues with this label, such as good-first-issue."); ("status", "string", "Only issues in this status."); ("query", "string", "Words the title holds.") ]
      []
      (fun arguments ->
        let words = Option.fold ~none:[] ~some:(fun query -> String.split_on_char ' ' (lower query)) (text "query" arguments) in
        Ok
          (`Assoc
             [
               ( "issues",
                 `List
                   (List.map
                      (fun issue -> issue_json t issue ~whole:`Row)
                      (List.filter
                         (fun (issue : Work.Issue.t) ->
                           Option.fold ~none:true ~some:(fun label -> List.mem label issue.labels) (text "label" arguments)
                           && Option.fold ~none:true ~some:(fun status -> lower status = lower issue.status.name) (text "status" arguments)
                           && List.for_all (fun word -> word = "" || contains (lower issue.title) word) words)
                         (List.sort (fun (one : Work.Issue.t) (other : Work.Issue.t) -> Chat.Stamp.compare other.created one.created) (issues ())))) );
             ]));
    tool "issue" "One issue with its description, its links both ways (each with the linked issue's key and title, or the Jira address of one outside the organization) and its comments."
      Reads
      [ ("id", "string", "The issue's id, or the key it kept from Jira (DREAM-12).") ]
      [ "id" ]
      (fun arguments -> needed "id" arguments (fun id -> known id (fun issue -> Ok (issue_json t issue ~whole:`Whole))));
    tool "boards" "The organization's boards: their columns and each card's issue." Reads [] [] (fun _ ->
        Ok
          (`Assoc
             [
               ( "boards",
                 `List
                   (List.map
                      (fun (board : Work.Board.t) ->
                        `Assoc
                          [
                            ("id", `String (Chat.Ulid.to_string board.id));
                            ("title", `String board.title);
                            ("columns", `List (List.map (fun column -> `String column) board.columns));
                            ("origin", origin_json board.origin);
                            ( "cards",
                              `List
                                (List.filter_map
                                   (fun (id, column) ->
                                     Option.map
                                       (fun (issue : Work.Issue.t) ->
                                         `Assoc
                                           [
                                             ("issue", `String (Chat.Ulid.to_string id));
                                             ("key", `String (Work.Issue.handle issue));
                                             ("title", `String issue.title);
                                             ("column", `String column);
                                             ("assignee", Option.fold ~none:`Null ~some:(fun who -> `String who) issue.assignee);
                                           ])
                                       (List.find_opt (fun (issue : Work.Issue.t) -> issue.id = id) (issues ())))
                                   board.cards) );
                          ])
                      (Work.Ledger.boards (ledger ()))) );
             ]));
    tool "docs" "The organization's docs: Markdown under docs/ of its workspace, each with its title and the page it was imported from." Reads [] [] (fun _ ->
        Ok (`Assoc [ ("docs", `List (List.map (fun (doc : Work.Doc.t) -> `Assoc [ ("path", `String doc.path); ("title", `String doc.title); ("origin", origin_json doc.origin) ]) (docs ()))) ]));
    tool "doc" "One doc's Markdown (without its front matter); a ```widget Name fence in it draws that widget in place." Reads
      [ ("path", "string", "The doc's path under docs/, as docs lists it.") ]
      [ "path" ]
      (fun arguments ->
        needed "path" arguments (fun path ->
            Option.fold ~none:(failed "unknown_doc" [ ("path", `String path) ])
              ~some:(fun (doc : Work.Doc.t) -> Ok (`Assoc [ ("path", `String doc.path); ("title", `String doc.title); ("origin", origin_json doc.origin); ("markdown", `String doc.body) ]))
              (List.find_opt (fun (doc : Work.Doc.t) -> doc.path = path) (docs ()))));
    tool "create_issue" "Files a native issue in the organization's workspace." Changes
      [ ("title", "string", "What the issue is about, in a line."); ("body", "string", "Its description, in Markdown."); ("labels", "string", "Labels, separated by commas.") ]
      [ "title" ]
      (fun arguments ->
        needed "title" arguments (fun title ->
            let subject = Chat.Ulid.fresh ~time:(millis ()) in
            let labels = Option.fold ~none:[] ~some:(fun labels -> List.filter (fun label -> label <> "") (List.map String.trim (String.split_on_char ',' labels))) (text "labels" arguments) in
            Result.map
              (fun () -> `Assoc [ ("id", `String (Chat.Ulid.to_string subject)) ])
              (record
                 [ (subject, Work.Event.Created Issue); (subject, Set (Title title)); (subject, Set (Body (Option.value ~default:"" (text "body" arguments)))); (subject, Set (Labels labels)) ])));
    tool "update_issue" "Changes an issue's title, status (by name, with its category: to_do, in_progress or done) or assignee." Changes
      [
        ("id", "string", "The issue's id or key.");
        ("title", "string", "The new title.");
        ("status", "string", "The new status name.");
        ("category", "string", "to_do, in_progress or done.");
        ("assignee", "string", "Who works on it; an empty string unassigns it.");
      ]
      [ "id" ]
      (fun arguments ->
        needed "id" arguments (fun id ->
            known id (fun issue ->
                let changes =
                  List.filter_map Fun.id
                    [
                      Option.map (fun title -> (issue.id, Work.Event.Set (Title title))) (text "title" arguments);
                      Option.map
                        (fun name -> (issue.id, Work.Event.Set (Status { name; category = Work.Event.category_of_string (Option.value ~default:"to_do" (text "category" arguments)) })))
                        (text "status" arguments);
                      (match Yojson.Safe.Util.member "assignee" arguments with `String _ -> Some (issue.id, Work.Event.Set (Assignee (text "assignee" arguments))) | _ -> None);
                    ]
                in
                Result.map (fun () -> `Assoc [ ("id", `String (Chat.Ulid.to_string issue.id)); ("changed", `Int (List.length changes)) ]) (record changes))));
    tool "comment" "Comments on an issue." Changes
      [ ("id", "string", "The issue's id or key."); ("text", "string", "The comment, in Markdown.") ]
      [ "id"; "text" ]
      (fun arguments ->
        needed "id" arguments (fun id -> needed "text" arguments (fun said -> known id (fun issue -> Result.map (fun () -> `Assoc [ ("id", `String (Chat.Ulid.to_string issue.id)) ]) (record [ (issue.id, Commented said) ])))));
    tool "move_card" "Moves an issue's card to a column of a board (no column takes it off the board)." Changes
      [ ("board", "string", "The board's id."); ("issue", "string", "The issue's id or key."); ("column", "string", "The column's name.") ]
      [ "board"; "issue" ]
      (fun arguments ->
        needed "board" arguments (fun board ->
            needed "issue" arguments (fun id ->
                known id (fun issue ->
                    Option.fold ~none:(failed "unknown_board" [ ("board", `String board) ])
                      ~some:(fun (found : Work.Board.t) ->
                        Result.map (fun () -> `Assoc [ ("board", `String board) ]) (record [ (found.id, Set (Card { issue = issue.id; column = text "column" arguments })) ]))
                      (List.find_opt (fun (found : Work.Board.t) -> Chat.Ulid.to_string found.id = board) (Work.Ledger.boards (ledger ())))))));
  ]

let onboarding_tools t =
  let person = t.profile.person in
  let access_folder = Filename.concat t.folder "access" in
  let mine () = List.filter (fun (request : Access.request) -> request.person = person) (Access.read ~folder:access_folder) in
  let state (request : Access.request) =
    match request.state with
    | Waiting -> [ ("state", `String "waiting"); ("by", `Null); ("note", `Null) ]
    | Granted { by } -> [ ("state", `String "granted"); ("by", `String (Org.name t.org by)); ("note", `Null) ]
    | Refused { by; note } -> [ ("state", `String "denied"); ("by", `String (Org.name t.org by)); ("note", `String note) ]
  in
  let needed key arguments found = Option.fold ~none:(failed "missing_argument" [ ("argument", `String key) ]) ~some:found (text key arguments) in
  [
    tool "progress"
      "The person's way in, from the journal: when they joined, toured the codebase, had a question answered, were granted access, started a goal, accepted a change and saw it merged; their time from joining to the first merged change, and the team's."
      Reads [] []
      (fun _ ->
        let progress = Progress.of_events ~person (Log.since t.log 0) in
        let hires = Progress.team ~folder:(Filename.concat t.folder "onboarding") in
        let times = List.sort Float.compare (List.map (fun (_, _, seconds) -> seconds) hires) in
        let count = List.length times in
        let median =
          match times with
          | [] -> `Null
          | _ :: _ -> `Float (if count mod 2 = 1 then List.nth times (count / 2) else (List.nth times ((count / 2) - 1) +. List.nth times (count / 2)) /. 2.)
        in
        Ok
          (match Progress.to_json progress with
          | `Assoc fields ->
              `Assoc
                (fields
                @ [
                    ("name", `String (Org.name t.org person));
                    ("role", `String t.profile.role);
                    ("team", `String t.profile.team);
                    ("hires", `List (List.map (fun (handle, name, seconds) -> `Assoc [ ("person", `String handle); ("name", `String name); ("seconds", `Float seconds) ]) hires));
                    ("median_seconds", median);
                  ])
          | other -> other));
    tool "people" "The organization's people (handle, name, team, title), who approves each capability, and who this person is." Reads [] [] (fun _ ->
        Ok
          (`Assoc
             [
               ("you", `String person);
               ( "members",
                 `List
                   (List.map
                      (fun (member : Org.member) ->
                        `Assoc [ ("handle", `String member.handle); ("name", `String member.name); ("email", `String member.email); ("team", `String member.team); ("title", `String member.title) ])
                      t.org.members) );
               ( "capabilities",
                 `List
                   (List.map
                      (fun (capability : Org.capability) ->
                        `Assoc
                          [
                            ("capability", `String capability.capability);
                            ("title", `String capability.title);
                            ("approvers", `List (List.map (fun handle -> `String (Org.name t.org handle)) capability.approvers));
                            ("granted", Option.fold ~none:`Null ~some:(fun (grant : Org.grant) -> `String (Org.name t.org grant.by)) (Org.granted t.org ~person ~capability:capability.capability));
                          ])
                      t.org.capabilities) );
             ]));
    tool "access" "This person's access requests and where each stands (waiting, granted or denied, by whom)." Reads [] [] (fun _ ->
        Ok
          (`Assoc
             [
               ( "requests",
                 `List
                   (List.map
                      (fun (request : Access.request) ->
                        `Assoc ([ ("access", `String (Chat.Ulid.to_string request.id)); ("capability", `String request.capability); ("reason", `String request.reason) ] @ state request))
                      (mine ())) );
             ]));
    tool "request_access"
      "Asks the organization's approvers of a capability (an integration such as sentry) for access to it. The request waits in each approver's review queue; nothing changes until one of them allows it, which turns the integration on for this person. Answers {access, approvers}, or the open request for it."
      Reads
      [ ("capability", "string", "The capability, as people lists it."); ("reason", "string", "Why the person needs it, in a sentence.") ]
      [ "capability"; "reason" ]
      (fun arguments ->
        needed "capability" arguments (fun capability ->
            needed "reason" arguments (fun reason ->
                match (Org.capability t.org capability, Org.granted t.org ~person ~capability) with
                | None, _ -> failed "unknown_capability" [ ("capability", `String capability) ]
                | Some _, Some grant -> failed "already_granted" [ ("capability", `String capability); ("by", `String (Org.name t.org grant.by)) ]
                | Some found, None -> (
                    let approvers = `List (List.map (fun handle -> `String (Org.name t.org handle)) found.approvers) in
                    match List.find_opt (fun (request : Access.request) -> request.capability = capability && request.state = Waiting) (mine ()) with
                    | Some waiting -> Ok (`Assoc [ ("access", `String (Chat.Ulid.to_string waiting.id)); ("approvers", approvers); ("state", `String "waiting") ])
                    | None -> (
                        let request = Chat.Ulid.fresh ~time:(millis ()) in
                        let stamp = Option.get (Chat.Stamp.make ~time:(millis ()) ~count:0) in
                        match Access.append ~folder:access_folder { id = request; request; stamp; change = Requested { person; capability; reason } } with
                        | Error (`Access (Access.Unwritable { path; report })) -> failed "unwritable" [ ("path", `String path); ("report", `String report) ]
                        | Error (`Access (Access.Unreadable _)) -> failed "unwritable" [ ("path", `String access_folder) ]
                        | Ok () ->
                            reconcile t;
                            Ok (`Assoc [ ("access", `String (Chat.Ulid.to_string request)); ("approvers", approvers); ("state", `String "waiting") ]))))));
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
  Lwt.bind (Lwt_unix.sleep 2.) (fun () ->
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
