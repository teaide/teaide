open Jsonkit.Primitives

module Wire = struct
  open Derived.Lenient

  type person = { login : string option; [@option] name : string option; [@option] kind : string option; [@key "type"] [@option] } [@@deriving of_json]
  type branch = { sha : string option; [@option] name : string option; [@key "ref"] [@option] } [@@deriving of_json]

  type pull = {
    number : int option; [@option]
    title : string option; [@option]
    user : Derived.Foreign.t option; [@option]
    head : Derived.Foreign.t option; [@option]
    base : Derived.Foreign.t option; [@option]
    body : string option; [@option]
    labels : Derived.Foreign.t list option; [@option]
    assignees : Derived.Foreign.t list option; [@option]
    updated_at : string option; [@option]
    html_url : string option; [@option]
  }
  [@@deriving of_json]

  type envelopes = {
    check_runs : Derived.Foreign.t list option; [@option]
    statuses : Derived.Foreign.t list option; [@option]
    review_threads : Derived.Foreign.t list option; [@option]
  }
  [@@deriving of_json]

  type commit_detail = { message : string option; [@option] author : person option; [@option] } [@@deriving of_json]
  type commit = {
    sha : string option; [@option]
    message : string option; [@option]
    author : Derived.Foreign.t option; [@option]
    commit : commit_detail option; [@option]
  }
  [@@deriving of_json]

  type app = { slug : string option; [@option] name : string option [@option] } [@@deriving of_json]
  type run = { name : string option; [@option] app : app option; [@option] status : string option; [@option] conclusion : string option [@option] }
  [@@deriving of_json]
  type status = { context : string option; [@option] state : string option [@option] } [@@deriving of_json]
  type file = {
    filename : string option; [@option]
    status : string option; [@option]
    previous_filename : string option; [@option]
    additions : int option; [@option]
    deletions : int option; [@option]
    patch : string option; [@option]
  }
  [@@deriving of_json]
  type comment = { path : string option; [@option] line : int option; [@option] author : Derived.Foreign.t option; [@option] body : string option [@option] }
  [@@deriving of_json]
  type thread = { is_resolved : bool option; [@option] comments : Derived.Foreign.t list option [@option] } [@@deriving of_json]
end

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
  let misshaped part json = Error (`Snapshot (Misshaped { part; found = Yojson.Safe.to_string json })) in
  let read decoder value = Result.to_option (Derived.Foreign.read decoder value) in
  let login value =
    match Derived.Foreign.given value with
    | `String value -> Some value
    | _ -> Option.bind (read Wire.person_of_json value) (fun person -> person.login)
  in
  let names values =
    List.filter_map
      (fun value ->
        match Derived.Foreign.given value with
        | `String name -> Some name
        | _ -> Option.bind (read Wire.person_of_json value) (fun person -> Option.fold ~none:person.login ~some:Option.some person.name))
      (Option.value ~default:[] values)
  in
  let listed part keyed json =
    match json with
    | `List items -> Ok (List.map Derived.Foreign.taken items)
    | _ -> (
        match keyed with
        | Some field -> (
            match Derived.read Wire.envelopes_of_json json with Ok known -> Ok (Option.value ~default:[] (field known)) | Error _ -> misshaped part json)
        | None -> misshaped part json)
  in
  let ( let* ) = Result.bind in
  let required part json = Option.to_result ~none:(`Snapshot (Misshaped { part; found = Yojson.Safe.to_string json })) in
  let* pull = Result.map_error (fun _ -> `Snapshot (Misshaped { part = "number"; found = Yojson.Safe.to_string answers.pull })) (Derived.read Wire.pull_of_json answers.pull) in
  let* number = required "number" answers.pull pull.number in
  let* title = required "title" answers.pull pull.title in
  let* author = required "user" answers.pull (Option.bind pull.user login) in
  let head = Option.bind pull.head (read Wire.branch_of_json) and base = Option.bind pull.base (read Wire.branch_of_json) in
  let given value = Option.fold ~none:`Null ~some:Derived.Foreign.given value in
  let* revision = required "head.sha" (given pull.head) (Option.bind head (fun branch -> branch.sha)) in
  let* head = required "head.ref" (given pull.head) (Option.bind head (fun branch -> branch.name)) in
  let* base = required "base.ref" (given pull.base) (Option.bind base (fun branch -> branch.name)) in
  let body = Option.value ~default:"" pull.body in
  let account_kind = Option.bind (Option.bind pull.user (read Wire.person_of_json)) (fun person -> person.kind) in
  let* files = listed "files" None answers.files in
  let* commits = listed "commits" None answers.commits in
  let* runs = listed "check_runs" (Some (fun items -> items.Wire.check_runs)) answers.checks in
  let* statuses = listed "statuses" (Some (fun items -> items.Wire.statuses)) answers.statuses in
  let* threads = listed "review_threads" (Some (fun items -> items.Wire.review_threads)) answers.threads in
  let commits =
    List.map
      (fun value -> Option.value ~default:{ Wire.sha = None; message = None; author = None; commit = None } (read Wire.commit_of_json value))
      commits
  in
  let message (commit : Wire.commit) =
    Option.fold ~none:(Option.bind commit.commit (fun commit -> commit.message)) ~some:Option.some commit.message
  in
  let commit_author (commit : Wire.commit) =
    let name person = Option.bind person (fun (person : Wire.person) -> person.name) in
    Option.value ~default:""
      (List.find_map Fun.id
         [ Option.bind commit.author login; name (Option.bind commit.author (read Wire.person_of_json));
           name (Option.bind commit.commit (fun detail -> detail.author)) ])
  in
  let checks : Protocol.pull_check list =
    List.map
      (fun run : Protocol.pull_check ->
        let run = Option.value ~default:{ Wire.name = None; app = None; status = None; conclusion = None } (read Wire.run_of_json run) in
        {
          name = Option.value ~default:"check" run.name;
          app = Option.value ~default:"" (Option.bind run.app (fun app -> Option.fold ~none:app.name ~some:Option.some app.slug));
          state =
            (match (run.status, run.conclusion) with
            | Some "completed", Some "success" -> Check_passed
            | Some "completed", Some ("neutral" | "skipped") -> Check_neutral
            | Some "completed", Some _ -> Check_failed
            | _ -> Check_pending);
        })
      runs
    @ List.map
        (fun status : Protocol.pull_check ->
          let status = Option.value ~default:{ Wire.context = None; state = None } (read Wire.status_of_json status) in
          {
            name = Option.value ~default:"status" status.context;
            app = "";
            state = (match status.state with Some "success" -> Check_passed | Some ("failure" | "error") -> Check_failed | _ -> Check_pending);
          })
        statuses
  in
  let attribution =
    Attribution.detect
      {
        author;
        account = (match account_kind with Some "Bot" -> App | _ -> Person);
        branch = head;
        body;
        labels = names pull.labels;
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
        match account_kind with
        | Some "Bot" -> List.find_opt (fun assignee -> assignee <> author && not (String.ends_with ~suffix:"[bot]" assignee) && assignee <> "Copilot") (names pull.assignees)
        | _ when String.ends_with ~suffix:"[bot]" author -> None
        | _ -> Some author)
  in
  Ok
    ({
       pull = key ~repository number;
       repository;
       number;
       revision;
       updated = Option.value ~default:"" pull.updated_at;
       title;
       url = Option.value ~default:"" pull.html_url;
       author;
       base;
       head;
       body;
       labels = names pull.labels;
       attribution;
       asked_by;
       task;
       task_link;
       checks;
       issues = answers.issues;
       commits =
         List.map
           (fun (commit : Wire.commit) : Protocol.pull_commit ->
             {
               sha = Option.value ~default:"" commit.sha;
               headline = List.hd (String.split_on_char '\n' (Option.value ~default:"" (message commit)));
               author = commit_author commit;
             })
           commits;
       files =
         List.map
           (fun file : Protocol.pull_file ->
             let file =
               Option.value ~default:{ Wire.filename = None; status = None; previous_filename = None; additions = None; deletions = None; patch = None }
                 (read Wire.file_of_json file)
             in
             {
               path = Option.value ~default:"" file.filename;
               change =
                 (match (file.status, file.previous_filename) with
                 | Some "added", _ -> File_added
                 | Some "removed", _ -> File_removed
                 | Some "renamed", Some from -> File_renamed { from }
                 | _ -> File_modified);
               additions = Option.value ~default:0 file.additions;
               deletions = Option.value ~default:0 file.deletions;
               patch = Option.value ~default:"" file.patch;
             })
           files;
       notes =
         List.concat_map
           (fun thread ->
             match read Wire.thread_of_json thread with
             | None | Some { comments = None; _ } -> []
             | Some { is_resolved; comments = Some comments } ->
                 let state : Protocol.note_state = match is_resolved with Some true -> Note_resolved | _ -> Note_open in
                 List.map
                   (fun comment : Protocol.pull_note ->
                     let comment = Option.value ~default:{ Wire.path = None; line = None; author = None; body = None } (read Wire.comment_of_json comment) in
                     {
                       path = Option.value ~default:"" comment.path;
                       line = comment.line;
                       author = Option.value ~default:"" (Option.bind comment.author login);
                       text = Option.value ~default:"" comment.body;
                       state;
                     })
                   comments)
           threads;
     }
      : Protocol.pull_snapshot)
