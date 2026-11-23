type answers = {
  pull : Yojson.Safe.t;
  files : Yojson.Safe.t;
  commits : Yojson.Safe.t;
  checks : Yojson.Safe.t;
  statuses : Yojson.Safe.t;
  threads : Yojson.Safe.t;
  issues : Protocol.linked_issue list;
}

type error = Misshaped of { part : string; found : string }

let key ~repository number = Protocol.Pull_id (Printf.sprintf "%s#%d" repository number)

let words text =
  String.split_on_char ' '
    (String.map (fun c -> match c with '\n' | '\r' | '\t' | '(' | ')' | '[' | ']' | ',' | ';' | '.' | ':' | '!' -> ' ' | c -> c) text)
  |> List.filter (fun word -> word <> "")

let linked body =
  let closing = [ "close"; "closes"; "closed"; "fix"; "fixes"; "fixed"; "resolve"; "resolves"; "resolved" ] in
  let rec scan found = function
    | verb :: reference :: rest when List.mem (String.lowercase_ascii verb) closing && String.starts_with ~prefix:"#" reference ->
        scan
          (Option.fold ~none:found
             ~some:(fun number -> if List.mem number found then found else found @ [ number ])
             (int_of_string_opt (String.sub reference 1 (String.length reference - 1))))
          rest
    | _ :: rest -> scan found rest
    | [] -> found
  in
  scan [] (words body)

let parse ~repository answers =
  let member key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text key json = match member key json with `String value -> Some value | _ -> None in
  let misshaped part json = Error (`Snapshot (Misshaped { part; found = Yojson.Safe.to_string json })) in
  let login json = match json with `String value -> Some value | `Assoc _ -> text "login" json | _ -> None in
  let names key json =
    match member key json with
    | `List items -> List.filter_map (fun item -> match item with `String name -> Some name | `Assoc _ -> Option.fold ~none:(text "login" item) ~some:Option.some (text "name" item) | _ -> None) items
    | _ -> []
  in
  let listed part key json = match (json, key) with `List items, _ -> Ok items | `Assoc _, Some key -> (match member key json with `List items -> Ok items | _ -> Ok []) | _ -> misshaped part json in
  let ( let* ) = Result.bind in
  let pull = answers.pull in
  let required part key json = Option.to_result ~none:(`Snapshot (Misshaped { part; found = Yojson.Safe.to_string json })) (text key json) in
  let* number = match member "number" pull with `Int number -> Ok number | _ -> misshaped "number" pull in
  let* title = required "title" "title" pull in
  let* author = Option.to_result ~none:(`Snapshot (Misshaped { part = "user"; found = Yojson.Safe.to_string pull })) (login (member "user" pull)) in
  let* revision = required "head.sha" "sha" (member "head" pull) in
  let* head = required "head.ref" "ref" (member "head" pull) in
  let* base = required "base.ref" "ref" (member "base" pull) in
  let body = Option.value ~default:"" (text "body" pull) in
  let* files = listed "files" None answers.files in
  let* commits = listed "commits" None answers.commits in
  let* runs = listed "check_runs" (Some "check_runs") answers.checks in
  let* statuses = listed "statuses" (Some "statuses") answers.statuses in
  let* threads = listed "review_threads" (Some "review_threads") answers.threads in
  let message commit = Option.fold ~none:(text "message" (member "commit" commit)) ~some:Option.some (text "message" commit) in
  let commit_author commit =
    Option.value ~default:""
      (List.find_map
         (fun found -> found)
         [ login (member "author" commit); text "name" (member "author" commit); text "name" (member "author" (member "commit" commit)) ])
  in
  let checks : Protocol.pull_check list =
    List.map
      (fun run : Protocol.pull_check ->
        {
          name = Option.value ~default:"check" (text "name" run);
          app = Option.value ~default:"" (List.find_map (fun found -> found) [ text "slug" (member "app" run); text "name" (member "app" run) ]);
          state =
            (match (text "status" run, text "conclusion" run) with
            | Some "completed", Some "success" -> Check_passed
            | Some "completed", Some ("neutral" | "skipped") -> Check_neutral
            | Some "completed", Some _ -> Check_failed
            | _ -> Check_pending);
        })
      runs
    @ List.map
        (fun status : Protocol.pull_check ->
          {
            name = Option.value ~default:"status" (text "context" status);
            app = "";
            state = (match text "state" status with Some "success" -> Check_passed | Some ("failure" | "error") -> Check_failed | _ -> Check_pending);
          })
        statuses
  in
  let attribution =
    Attribution.detect
      {
        author;
        account = (match text "type" (member "user" pull) with Some "Bot" -> App | _ -> Person);
        branch = head;
        body;
        labels = names "labels" pull;
        messages = List.filter_map message commits;
        apps = List.filter_map (fun (check : Protocol.pull_check) -> if check.app = "" then None else Some check.app) checks;
      }
  in
  let lines = List.map String.trim (String.split_on_char '\n' body) in
  let after prefixes line =
    List.find_map
      (fun prefix ->
        if String.starts_with ~prefix (String.lowercase_ascii line) then Some (String.trim (String.sub line (String.length prefix) (String.length line - String.length prefix))) else None)
      prefixes
  in
  let task_link =
    List.find_map
      (fun word ->
        let url = List.fold_left (fun url stop -> List.hd (String.split_on_char stop url)) word [ ')'; ']'; '>'; '"' ] in
        if List.exists (fun host -> String.starts_with ~prefix:("https://" ^ host) url) [ "chatgpt.com/codex/tasks/"; "app.devin.ai/sessions/"; "cursor.com/background-agent"; "cursor.com/agents"; "claude.ai/code/" ]
        then Some url
        else None)
      (String.split_on_char ' ' (String.map (fun c -> match c with '\n' | '\r' | '\t' | '(' -> ' ' | c -> c) body))
  in
  let task =
    let rec section = function
      | heading :: rest when List.mem (String.lowercase_ascii heading) [ "## prompt"; "## task"; "### prompt"; "### task" ] ->
          Option.map String.trim (List.find_opt (fun line -> line <> "") rest)
      | line :: rest -> Option.fold ~none:(section rest) ~some:Option.some (after [ "prompt:"; "task:" ] line)
      | [] -> None
    in
    Option.fold
      ~none:(Option.map (fun (issue : Protocol.linked_issue) -> Printf.sprintf "#%d %s" issue.number issue.title) (List.nth_opt answers.issues 0))
      ~some:Option.some (section lines)
  in
  let asked_by =
    let requested =
      List.find_map
        (fun line ->
          Option.bind (after [ "requested by:"; "requested by" ] line) (fun rest ->
              List.find_map
                (fun word -> if String.starts_with ~prefix:"@" word && String.length word > 1 then Some (String.sub word 1 (String.length word - 1)) else None)
                (words rest)))
        lines
    in
    match (attribution.vendor, requested) with
    | _, Some login -> Some login
    | Human, None -> Some author
    | Other_bot, None -> None
    | (Claude_code | Codex | Cursor | Copilot | Devin), None -> (
        match text "type" (member "user" pull) with
        | Some "Bot" -> List.find_opt (fun assignee -> assignee <> author && not (String.ends_with ~suffix:"[bot]" assignee) && assignee <> "Copilot") (names "assignees" pull)
        | _ when String.ends_with ~suffix:"[bot]" author -> None
        | _ -> Some author)
  in
  Ok
    ({
       pull = key ~repository number;
       repository;
       number;
       revision;
       updated = Option.value ~default:"" (text "updated_at" pull);
       title;
       url = Option.value ~default:"" (text "html_url" pull);
       author;
       base;
       head;
       body;
       labels = names "labels" pull;
       attribution;
       asked_by;
       task;
       task_link;
       checks;
       issues = answers.issues;
       commits =
         List.map
           (fun commit : Protocol.pull_commit ->
             {
               sha = Option.value ~default:"" (text "sha" commit);
               headline = List.hd (String.split_on_char '\n' (Option.value ~default:"" (message commit)));
               author = commit_author commit;
             })
           commits;
       files =
         List.map
           (fun file : Protocol.pull_file ->
             let count key = match member key file with `Int count -> count | _ -> 0 in
             {
               path = Option.value ~default:"" (text "filename" file);
               change =
                 (match (text "status" file, text "previous_filename" file) with
                 | Some "added", _ -> File_added
                 | Some "removed", _ -> File_removed
                 | Some "renamed", Some from -> File_renamed { from }
                 | _ -> File_modified);
               additions = count "additions";
               deletions = count "deletions";
               patch = Option.value ~default:"" (text "patch" file);
             })
           files;
       notes =
         List.concat_map
           (fun thread ->
             let state : Protocol.note_state = match member "is_resolved" thread with `Bool true -> Note_resolved | _ -> Note_open in
             match member "comments" thread with
             | `List comments ->
                 List.map
                   (fun comment : Protocol.pull_note ->
                     {
                       path = Option.value ~default:"" (text "path" comment);
                       line = (match member "line" comment with `Int line -> Some line | _ -> None);
                       author = Option.value ~default:"" (login (member "author" comment));
                       text = Option.value ~default:"" (text "body" comment);
                       state;
                     })
                   comments
             | _ -> [])
           threads;
     }
      : Protocol.pull_snapshot)
