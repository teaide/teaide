open Jsonkit.Primitives

(** An operation that stops on conflicts until the person resolves them. *)
type operation = Merging [@name "merge"] | Rebasing [@name "rebase"] [@@deriving to_json] [@@compact_variants]

(** The git command that failed and what it said. *)
type failed = { command : string list; report : string } [@@deriving to_json]

(** A hunk by its place among its file's, with the header it has now where that matters. *)
type at_hunk = { path : string; index : int; header : string option [@option] [@drop_default] } [@@deriving to_json]

(** A merge or rebase stopped on these files. *)
type stopped = { operation : operation; paths : string list } [@@deriving to_json]

(** Why a git call failed. *)
type error =
  | Failed of failed  (** git's own complaint: its stderr, or its stdout when stderr is empty. *)
  | Not_installed  (** No git program on the PATH. *)
  | No_paths
  | Bad_branch of string
  | Bad_commit of string
  | Bad_tag of string
  | Empty_message
  | Committed_unread  (** The commit was made, but reading it back failed. *)
  | Unparsed_commit of string
  | Unparsed_hunk of string  (** A hunk header git wrote that does not read as one. *)
  | No_hunk of at_hunk
  | Stale_hunk of at_hunk  (** The hunk at [index] is no longer the one the caller saw. *)
  | Patch_rejected of Files.reported
  | Nothing_to_commit
  | Nothing_to_amend  (** No commit exists yet. *)
  | Detached_head
  | No_remote
  | Unknown_remote of string  (** Not one of the repository's remotes. *)
  | No_upstream of string  (** The branch tracks no remote branch. *)
  | Rejected_push of string  (** The remote refused: it has commits this branch lacks. *)
  | Auth_required of string  (** The remote wants credentials git could not supply without a prompt. *)
  | Merge_conflict of stopped
  | Uncommitted_changes of string  (** Local changes the operation would overwrite. *)
  | Branch_exists of string
  | Tag_exists of string
  | Not_merged of string  (** The branch to delete has commits no other branch holds. *)
  | Checked_out of string  (** The branch to delete is the current one. *)
  | Not_conflicted of string
  | Markers_left of string  (** The file still holds conflict markers. *)
  | Nothing_in_progress

(** One hunk of a diff: a run of changed lines with context around them. *)
module Hunk = struct
  (** What a line does. *)
  type kind = Context [@name "context"] | Added [@name "added"] | Removed [@name "removed"] [@@deriving to_json, jsonschema] [@@compact_variants]

  (** Whether a line ends with a newline, or is the file's unterminated last line. *)
  type ending = Newline | Unterminated

  (** One line of a hunk. *)
  type line = { kind : kind; text : string; ending : ending }

  (** Lines of a file: the first one and how many. *)
  type range = { start : int; count : int }

  (** One hunk: its [@@] header, the ranges it covers before and after, and its lines. *)
  type t = { header : string; before : range; after : range; lines : line list }

  (** A line as a client reads it. *)
  type shown = { kind : kind; text : string } [@@deriving to_json, jsonschema]

  (** A hunk as a client reads it, with its place among the file's. *)
  type numbered = {
    index : int;
    header : string;
    old_start : int; [@key "oldStart"]
    old_lines : int; [@key "oldLines"]
    new_start : int; [@key "newStart"]
    new_lines : int; [@key "newLines"]
    lines : shown list;
  }
  [@@deriving to_json, jsonschema]

  let numbered index (hunk : t) =
    {
      index;
      header = hunk.header;
      old_start = hunk.before.start;
      old_lines = hunk.before.count;
      new_start = hunk.after.start;
      new_lines = hunk.after.count;
      lines = List.map (fun (line : line) -> { kind = line.kind; text = line.text }) hunk.lines;
    }
end

(** One file's diff: the lines before its first hunk, then its hunks. *)
module Patch = struct
  (** The diff of one file. *)
  type t = { head : string list; hunks : Hunk.t list }

  let parse text =
    let opened header =
      let range sign field =
        match String.split_on_char ',' field with
        | [ start ] when String.starts_with ~prefix:sign start ->
            Option.map (fun start -> { Hunk.start; count = 1 }) (int_of_string_opt (String.sub start 1 (String.length start - 1)))
        | [ start; count ] when String.starts_with ~prefix:sign start -> (
            match (int_of_string_opt (String.sub start 1 (String.length start - 1)), int_of_string_opt count) with
            | Some start, Some count -> Some { Hunk.start; count }
            | _ -> None)
        | _ -> None
      in
      match String.split_on_char ' ' header with
      | "@@" :: older :: newer :: "@@" :: _ ->
          Option.bind (range "-" older) (fun before -> Option.map (fun after -> { Hunk.header; before; after; lines = [] }) (range "+" newer))
      | _ -> None
    in
    let ended (head, hunks) =
      {
        head = List.rev (List.filter (fun row -> row <> "") head);
        hunks = List.rev_map (fun (hunk : Hunk.t) -> { hunk with lines = List.rev hunk.lines }) hunks;
      }
    in
    Result.map ended
      (List.fold_left
         (fun parsed row ->
           Result.bind parsed (fun (head, hunks) ->
               match (hunks, row) with
               | _, row when String.starts_with ~prefix:"@@ " row ->
                   Option.to_result ~none:(`Git (Unparsed_hunk row)) (Option.map (fun hunk -> (head, hunk :: hunks)) (opened row))
               | [], row -> Ok (row :: head, [])
               | (hunk : Hunk.t) :: rest, "" -> Ok (head, hunk :: rest)
               | hunk :: rest, row -> (
                   let text = String.sub row 1 (String.length row - 1) in
                   let grown kind = Ok (head, { hunk with lines = { Hunk.kind; text; ending = Newline } :: hunk.lines } :: rest) in
                   match (row.[0], hunk.lines) with
                   | ' ', _ -> grown Context
                   | '+', _ -> grown Added
                   | '-', _ -> grown Removed
                   | '\\', last :: lines -> Ok (head, { hunk with lines = { last with ending = Unterminated } :: lines } :: rest)
                   | _ -> Ok (head, hunk :: rest))))
         (Ok ([], []))
         (String.split_on_char '\n' text))

  let only patch index =
    let written (hunk : Hunk.t) =
      hunk.header
      :: List.concat_map
           (fun (line : Hunk.line) ->
             let sign = match line.kind with Context -> " " | Added -> "+" | Removed -> "-" in
             match line.ending with Newline -> [ sign ^ line.text ] | Unterminated -> [ sign ^ line.text; "\\ No newline at end of file" ])
           hunk.lines
    in
    Option.map (fun hunk -> (hunk, String.concat "\n" (patch.head @ written hunk) ^ "\n")) (List.nth_opt (List.filteri (fun at _ -> at = index) patch.hunks) 0)
end

let call ?(input = "") root arguments =
  let quiet =
    [ "LC_ALL=C"; "GIT_TERMINAL_PROMPT=0"; "GIT_EDITOR=true"; "GIT_MERGE_AUTOEDIT=no" ]
    @ Option.fold ~none:[ "GIT_SSH_COMMAND=ssh -o BatchMode=yes" ] ~some:(fun _ -> []) (Sys.getenv_opt "GIT_SSH_COMMAND")
  in
  match Result.map (fun program -> Unix.open_process_args_full program (Array.of_list (program :: "-c" :: "core.quotePath=false" :: "-C" :: root :: arguments)) (Array.append (Array.of_list quiet) (Unix.environment ()))) (Git_program.located (Sys.getenv_opt "PATH")) with
  | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Error (`Git Not_installed)
  | Ok (output, entry, errors) ->
      output_string entry input;
      close_out entry;
      let text = In_channel.input_all output in
      let report = match String.trim (In_channel.input_all errors) with "" -> String.trim text | said -> said in
      Ok (Unix.close_process_full (output, entry, errors), text, report)

let run ?input root arguments =
  Result.bind (call ?input root arguments) (function
    | Unix.WEXITED 0, text, _ -> Ok text
    | _, _, report -> Error (`Git (Failed { command = arguments; report })))

let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text)

(** One commit as [git log --format=%x1e%cs --name-only] prints it: its day (YYYY-MM-DD) and the files it touched. *)
type touch = { day : string; files : string list }

let touches output =
  List.filter_map (fun record -> match lines record with day :: files -> Some { day; files } | [] -> None) (String.split_on_char '\x1e' output)

let position text fragment =
  let size = String.length fragment in
  let rec from i = if i + size > String.length text then None else if String.sub text i size = fragment then Some i else from (i + 1) in
  from 0

let refs decorations =
  List.concat_map
    (fun name ->
      match String.trim name with
      | "" -> []
      | name when String.starts_with ~prefix:"HEAD -> " name -> [ "HEAD"; String.sub name 8 (String.length name - 8) ]
      | name -> [ name ])
    (String.split_on_char ',' decorations)

(** How a file differs, or why git does not follow it. *)
type status =
  | Added [@name "added"]
  | Deleted [@name "deleted"]
  | Renamed [@name "renamed"]
  | Copied [@name "copied"]
  | Modified [@name "modified"]
  | Untracked [@name "untracked"]
  | Conflicted [@name "conflicted"]
[@@deriving to_json, jsonschema] [@@compact_variants]

type entry = { path : string; status : status } [@@deriving to_json, jsonschema]

let name_status output =
  let entry code path =
    let status = match code.[0] with 'A' -> Added | 'D' -> Deleted | 'R' -> Renamed | 'C' -> Copied | _ -> Modified in
    { path; status }
  in
  let rec read = function
    | code :: first :: rest when String.length code > 0 -> (
        match (code.[0], rest) with ('R' | 'C'), renamed :: rest -> entry code renamed :: read rest | _ -> entry code first :: read rest)
    | _ -> []
  in
  read (String.split_on_char '\000' output)

let conflicted root = Result.map lines (run root [ "diff"; "--name-only"; "--diff-filter=U" ])

let underway root =
  let present path = Option.map (fun _ -> path) (Result.to_option (run root [ "rev-parse"; "-q"; "--verify"; path ])) in
  let folder name =
    Option.bind
      (Result.to_option (run root [ "rev-parse"; "--git-path"; name ]))
      (fun path ->
        let path = String.trim path in
        if Sys.file_exists (if Filename.is_relative path then Filename.concat root path else path) then Some Rebasing else None)
  in
  List.find_map
    (fun probe -> probe ())
    [ (fun () -> Option.map (fun _ -> Merging) (present "MERGE_HEAD")); (fun () -> folder "rebase-merge"); (fun () -> folder "rebase-apply") ]

let settled root operation outcome =
  match outcome with
  | Ok output -> Ok output
  | Error failure -> (
      match conflicted root with Ok (_ :: _ as paths) -> Error (`Git (Merge_conflict { operation; paths })) | Ok [] | Error _ -> Error failure)

let classified table outcome =
  Result.map_error
    (function
      | `Git (Failed { report; _ }) as failure ->
          Option.value ~default:failure (List.find_map (fun (fragment, error) -> Option.map (fun _ -> `Git (error report)) (position report fragment)) table)
      | failure -> failure)
    outcome

type chosen = { paths : string list } [@@deriving to_json]
type said = { output : string } [@@deriving to_json]
type file_pair = { path : string; language : string; before : string; after : string } [@@deriving to_json, jsonschema]
type commit = { hash : string; author : string; date : string; subject : string; refs : string list } [@@deriving to_json, jsonschema]

(** A file's text on both ends of a side, or why it is not here. *)
type texts = Shown of { before : string; after : string } [@name "shown"] | Large [@name "large"] | Binary [@name "binary"] | Omitted [@name "omitted"]
[@@deriving to_json, jsonschema] [@@compact_variants]

type following = Tracking [@name "tracking"] | Gone [@name "gone"] [@@deriving to_json, jsonschema] [@@compact_variants]
type upstream = { name : string; state : following; ahead : int; behind : int } [@@deriving to_json, jsonschema]
type head = Attached [@name "attached"] | Detached [@name "detached"] | Unborn [@name "unborn"] [@@deriving to_json, jsonschema] [@@compact_variants]
type staged = Yes [@name "yes"] | No [@name "no"] [@@deriving to_json, jsonschema] [@@compact_variants]
type changed = { path : string; status : status; staged : staged } [@@deriving to_json, jsonschema]
type status_answer = { branch : string; head : head; upstream : upstream option; files : changed list } [@@deriving to_json, jsonschema]
type log = { limit : Derived.Number.t option [@option] [@description "How many commits, 20 by default"] } [@@deriving of_json, jsonschema]
type log_answer = { commits : commit list } [@@deriving to_json, jsonschema]
type diff = { path : string [@description "Path from the project root"] } [@@deriving of_json, jsonschema]
type branches_answer = { current : string; branches : string list; remotes : string list } [@@deriving to_json, jsonschema]

type hunks = {
  path : string; [@description "Path from the project root"]
  staged : Derived.Flag.t option; [@option] [@description "true for the staged changes; the unstaged ones by default"]
}
[@@deriving of_json, jsonschema]

type hunks_answer = { path : string; staged : bool; hunks : Hunk.numbered list } [@@deriving to_json, jsonschema]

type changes = { limit : Derived.Number.t option [@option] [@description "How many files carry their hunks and texts, 40 by default"] }
[@@deriving of_json, jsonschema]

type side = { hunks : Hunk.numbered list; texts : texts } [@@deriving to_json, jsonschema]
type file = { path : string; status : status; staged : side option; unstaged : side option } [@@deriving to_json, jsonschema]
type changes_answer = { branch : string; files : file list; left_out : string list } [@@deriving to_json, jsonschema]

type incoming = {
  prefix : string option; [@option] [@description "Only branches whose name starts with it, such as teaide/"]
  branches : string list option; [@option] [@description "Only these branches, by name"]
}
[@@deriving of_json, jsonschema]

type incoming_branch = { name : string; ahead : int; base : string; files : entry list } [@@deriving to_json, jsonschema]
type incoming_answer = { branch : string; incoming : incoming_branch list } [@@deriving to_json, jsonschema]
type preview = { branch : string [@description "The branch to bring in"] } [@@deriving of_json, jsonschema]
type preview_file = { path : string; status : status; texts : texts } [@@deriving to_json]
type preview_answer = { branch : string; into : string; base : string; ahead : int; files : preview_file list } [@@deriving to_json]

type stage_hunk = {
  path : string; [@description "Path from the project root"]
  index : Derived.Number.t; [@description "The hunk's index in git_hunks, from 0"]
  header : string option; [@option] [@description "The hunk's header as git_hunks gave it; refused as stale when it changed"]
}
[@@deriving of_json, jsonschema]

type mark = { kind : status; start : int; end_ : int; [@key "end"] removed : int } [@@deriving to_json]
type line_changes_answer = { path : string; changes : mark list } [@@deriving to_json]

type stage = { paths : Derived.Lines.t [@description "Paths from the project root: a JSON array of strings or one path per line"] }
[@@deriving of_json, jsonschema]

type trash = { path : string; trash : string } [@@deriving to_json]
type discard_answer = { paths : string list; trash : trash list } [@@deriving to_json]

type commit2 = {
  message : string; [@description "The commit message"]
  amend : Derived.Flag.t option; [@option] [@description "true to rewrite the last commit instead of adding one"]
  signoff : Derived.Flag.t option; [@option] [@description "true to add a Signed-off-by line"]
}
[@@deriving of_json, jsonschema]

type commit_answer = { hash : string; subject : string } [@@deriving to_json]
type checkout = { branch : string [@description "The branch name"] } [@@deriving of_json, jsonschema]
type checkout_answer = { branch : string } [@@deriving to_json]
type create_branch = { name : string [@description "The new branch name"] } [@@deriving of_json, jsonschema]

type branch_create = {
  name : string; [@description "The new branch name"]
  from : string option; [@option] [@description "Where it starts: a commit, branch or tag; HEAD by default"]
}
[@@deriving of_json, jsonschema]

type branch_create_answer = { branch : string; from : string } [@@deriving to_json]

type branch_delete = {
  name : string; [@description "The branch name"]
  force : Derived.Flag.t option; [@option] [@description "true to delete an unmerged branch"]
}
[@@deriving of_json, jsonschema]

type branch_rename = {
  name : string option; [@option] [@description "The branch to rename; the current one by default"]
  to_ : string; [@key "to"] [@description "The new name"]
}
[@@deriving of_json, jsonschema]

type branch_rename_answer = { from : string; branch : string } [@@deriving to_json]
type merge = { branch : string [@description "The branch or commit to merge"] } [@@deriving of_json, jsonschema]
type merge_answer = { output : string; head : string } [@@deriving to_json]
type rebase = { onto : string [@description "The branch or commit to rebase onto"] } [@@deriving of_json, jsonschema]
type conflicts_file = { path : string; language : string; regions : int } [@@deriving to_json, jsonschema]
type progress = Merge [@name "merge"] | Rebase [@name "rebase"] | Nothing [@name "none"] [@@deriving to_json, jsonschema] [@@compact_variants]
type conflicts_answer = { operation : progress; files : conflicts_file list } [@@deriving to_json, jsonschema]

type choice = Ours [@name "ours"] | Theirs [@name "theirs"] | Both [@name "both"] | Resolved [@name "resolved"]
[@@deriving json, jsonschema] [@@compact_variants]

type resolve = { path : string; [@description "Path from the project root"] choice : choice [@description "ours, theirs, both or resolved"] }
[@@deriving of_json, jsonschema]

type resolve_answer = { path : string; choice : choice } [@@deriving to_json]
type fetch_answer = { remotes : string list; output : string } [@@deriving to_json]
type push_answer = { branch : string; output : string } [@@deriving to_json]
type remote = { name : string; url : string } [@@deriving to_json, jsonschema]
type remotes_answer = { remotes : remote list } [@@deriving to_json, jsonschema]

type checkout_pull_request = {
  number : Derived.Number.t; [@description "The pull request number"]
  branch : string; [@description "The pull request's head branch; the local branch is pr/<number>/<branch>, so it never resets one of yours"]
  remote : string option; [@option] [@description "The remote to fetch from; origin, else the only remote"]
}
[@@deriving of_json, jsonschema]

type checkout_pull_request_answer = { branch : string; number : int; remote : string; head : string } [@@deriving to_json]
type tag = { name : string; hash : string; date : string; subject : string } [@@deriving to_json, jsonschema]
type tags_answer = { tags : tag list } [@@deriving to_json, jsonschema]

type tag_create = {
  name : string; [@description "The tag name"]
  hash : string option; [@option] [@description "The commit to tag; HEAD by default"]
  message : string option; [@option] [@description "A message, for an annotated tag"]
}
[@@deriving of_json, jsonschema]

type tag_create_answer = { tag : string; hash : string } [@@deriving to_json]
type graph = { limit : Derived.Number.t option [@option] [@description "How many commits, 100 by default"] } [@@deriving of_json, jsonschema]

type graph_commit = { hash : string; parents : string list; refs : string list; author : string; date : string; subject : string; lane : int }
[@@deriving to_json, jsonschema]

type graph_answer = { commits : graph_commit list } [@@deriving to_json, jsonschema]

type hotspots = {
  since : string option; [@option] [@description "How far back, as git understands it (e.g. 1.year, 6.months); all history by default"]
  limit : Derived.Number.t option; [@option] [@description "How many files, 25 by default"]
}
[@@deriving of_json, jsonschema]

type hotspots_file = { path : string; commits : int; lines : int; score : int } [@@deriving to_json, jsonschema]
type hotspots_answer = { files : hotspots_file list } [@@deriving to_json, jsonschema]

type churn = {
  since : string option; [@option] [@description "How far back, as git understands it (e.g. 6.months, 2.years); 1.year by default"]
  limit : Derived.Number.t option; [@option] [@description "How many files, 12 by default"]
}
[@@deriving of_json, jsonschema]

type churn_file = { path : string; total : int; counts : int list } [@@deriving to_json, jsonschema]
type churn_answer = { months : string list; files : churn_file list } [@@deriving to_json, jsonschema]

type file_history = {
  path : string; [@description "Path from the project root"]
  limit : Derived.Number.t option; [@option] [@description "How many commits, 50 by default"]
}
[@@deriving of_json, jsonschema]

type file_history_answer = { path : string; commits : commit list } [@@deriving to_json]

type compare = {
  from : string; [@description "The older commit, branch or tag"]
  to_ : string; [@key "to"] [@description "The newer commit, branch or tag"]
  path : string option; [@option] [@description "One file to compare"]
}
[@@deriving of_json, jsonschema]

type compare_answer = { from : string; to_ : string; [@key "to"] files : entry list } [@@deriving to_json]
type blame_line = { line : int; hash : string; author : string; date : string; text : string } [@@deriving to_json]
type blame_answer = { lines : blame_line list } [@@deriving to_json]

type owners = { path : string option [@option] [@description "A file or directory from the project root; the whole repository by default"] }
[@@deriving of_json, jsonschema]

type rule = { pattern : string; owners : string list; line : int } [@@deriving to_json, jsonschema]
type decisive = { pattern : string; line : int } [@@deriving to_json, jsonschema]
type problem = { line : int; text : string; why : string } [@@deriving to_json, jsonschema]
type author = { name : string; email : string; commits : int; added : int; removed : int } [@@deriving to_json, jsonschema]

type owners_answer = {
  file : string option;
  rules : rule list;
  problems : problem list;
  path : string;
  owners : string list;
  rule : decisive option;
  authors : author list;
}
[@@deriving to_json, jsonschema]

type show = { hash : string [@description "A commit hash or reference"] } [@@deriving of_json, jsonschema]

type show_answer = { hash : string; author : string; date : string; subject : string; body : string; parents : string list; files : entry list }
[@@deriving to_json]

let tools_at root =
  let failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Git error ->
        let code, id, text =
          match error with
          | Failed ({ command; report } as failed) ->
              ("git_failed", Tool.Described (failed_to_json failed), "git " ^ String.concat " " command ^ " failed" ^ if report = "" then "" else ": " ^ report)
          | Not_installed -> ("not_installed", Tool.Nothing, "git is not installed: no git program is on the PATH")
          | No_paths -> ("no_paths", Tool.Nothing, "Missing argument paths")
          | Bad_branch name -> ("bad_branch", Tool.Named name, "Invalid branch name: " ^ name)
          | Bad_commit name -> ("bad_commit", Tool.Named name, "Invalid commit: " ^ name)
          | Bad_tag name -> ("bad_tag", Tool.Named name, "Invalid tag name: " ^ name)
          | Empty_message -> ("empty_message", Tool.Nothing, "Empty commit message")
          | Committed_unread -> ("committed_unread", Tool.Nothing, "The commit was made, but reading it back failed")
          | Unparsed_commit name -> ("unparsed_commit", Tool.Named name, "Cannot read commit " ^ name)
          | Unparsed_hunk header -> ("unparsed_hunk", Tool.Named header, "Cannot read the hunk header " ^ header)
          | No_hunk ({ path; index; _ } as hunk) -> ("no_hunk", Tool.Described (at_hunk_to_json hunk), Printf.sprintf "No hunk %d in %s" index path)
          | Stale_hunk ({ path; index; _ } as hunk) -> ("stale_hunk", Tool.Described (at_hunk_to_json hunk), Printf.sprintf "Hunk %d of %s changed since it was read" index path)
          | Patch_rejected rejected -> ("patch_rejected", Tool.Described (Files.reported_to_json rejected), "The hunk no longer applies to " ^ rejected.path)
          | Nothing_to_commit -> ("nothing_to_commit", Tool.Nothing, "Nothing is staged to commit")
          | Nothing_to_amend -> ("nothing_to_amend", Tool.Nothing, "There is no commit to amend")
          | Detached_head -> ("detached_head", Tool.Nothing, "HEAD is detached: switch to a branch first")
          | No_remote -> ("no_remote", Tool.Nothing, "The repository has no remote")
          | Unknown_remote name -> ("unknown_remote", Tool.Named name, "Not a remote of this repository: " ^ name)
          | No_upstream branch -> ("no_upstream", Tool.Named branch, "The branch " ^ branch ^ " tracks no remote branch")
          | Rejected_push report -> ("rejected_push", Tool.Named report, "The remote rejected the push: pull first")
          | Auth_required report -> ("auth_required", Tool.Named report, "The remote needs credentials")
          | Merge_conflict stopped -> ("merge_conflict", Tool.Described (stopped_to_json stopped), "Conflicts in " ^ String.concat ", " stopped.paths)
          | Uncommitted_changes report -> ("uncommitted_changes", Tool.Named report, "Local changes would be overwritten")
          | Branch_exists name -> ("branch_exists", Tool.Named name, "The branch already exists: " ^ name)
          | Tag_exists name -> ("tag_exists", Tool.Named name, "The tag already exists: " ^ name)
          | Not_merged name -> ("not_merged", Tool.Named name, "The branch is not fully merged: " ^ name)
          | Checked_out name -> ("checked_out", Tool.Named name, "The branch is checked out: " ^ name)
          | Not_conflicted path -> ("not_conflicted", Tool.Named path, "No conflict in " ^ path)
          | Markers_left path -> ("markers_left", Tool.Named path, "Conflict markers remain in " ^ path)
          | Nothing_in_progress -> ("nothing_in_progress", Tool.Nothing, "No merge or rebase is in progress")
        in
        { Tool.code; id; text }
  in
  let chosen given = Result.bind (Files.paths given) (function [] -> Error (`Git No_paths) | paths -> Ok paths) in
  let on_paths given command =
    Result.map_error failure (Result.bind (chosen given) (fun paths -> Result.map (fun _ -> ({ paths } : chosen)) (run root (command @ ("--" :: paths)))))
  in
  let named check name = if name = "" || name.[0] = '-' then Error (`Git (check name)) else Ok name in
  let branch name = named (fun name -> Bad_branch name) name in
  let commit name = named (fun name -> Bad_commit name) name in
  let said output = Ok { output = String.trim output } in
  let file_pair path before after = { path; language = Files.language path; before; after } in
  let commits output =
    List.filter_map
      (fun line ->
        match String.split_on_char '\x1f' line with
        | [ hash; author; date; decorations; subject ] -> Some { hash; author; date; subject; refs = refs decorations }
        | _ -> None)
      (lines output)
  in
  let changes side ~context path =
    let common = [ "diff"; "--no-color"; "--no-ext-diff"; "--src-prefix=a/"; "--dst-prefix=b/"; "-U" ^ string_of_int context ] in
    let read =
      match side with
      | `Staged -> run root (common @ [ "--cached"; "--"; path ])
      | `Unstaged -> (
          match run root [ "ls-files"; "--error-unmatch"; "--"; path ] with
          | Ok _ -> run root (common @ [ "--"; path ])
          | Error _ when Sys.file_exists (Filename.concat root path) -> (
              Result.bind (call root (common @ [ "--no-index"; "--"; "/dev/null"; path ])) (function
                | Unix.WEXITED (0 | 1), text, _ -> Ok text
                | _, _, report -> Error (`Git (Failed { command = common @ [ "--no-index"; path ]; report }))))
          | Error _ -> Ok "")
    in
    Result.bind read Patch.parse
  in
  let on_hunk { path; index = Number index; header } side apply =
    Result.map_error failure
      (let open Result.Syntax in
       let* path = Files.inside path in
       let* patch = changes side ~context:3 path in
       let* (hunk : Hunk.t), text = Option.to_result ~none:(`Git (No_hunk { path; index; header = None })) (Patch.only patch index) in
       let expected = Option.value ~default:hunk.header header in
       if expected <> hunk.header then Error (`Git (Stale_hunk { path; index; header = Some hunk.header }))
       else
         let+ () = apply path text in
         ({ path; index; header = Some hunk.header } : at_hunk))
  in
  let applied path text arguments =
    Result.map_error
      (function `Git (Failed { report; _ }) -> `Git (Patch_rejected { path; report }) | other -> other)
      (Result.map ignore (run ~input:text root ([ "apply"; "--whitespace=nowarn" ] @ arguments @ [ "-" ])))
  in
  let current () = Result.map_error (fun _ -> `Git Detached_head) (Result.map String.trim (run root [ "symbolic-ref"; "-q"; "--short"; "HEAD" ])) in
  let remotes () =
    Result.bind (run root [ "remote" ]) (fun output -> match lines output with [] -> Error (`Git No_remote) | first :: _ as names -> Ok (first, names))
  in
  let upstream branch =
    Result.map_error (fun _ -> `Git (No_upstream branch)) (run root [ "rev-parse"; "--abbrev-ref"; "--symbolic-full-name"; "@{upstream}" ])
  in
  let networked arguments =
    classified
      [
        ("Authentication failed", fun report -> Auth_required report);
        ("could not read Username", fun report -> Auth_required report);
        ("could not read Password", fun report -> Auth_required report);
        ("terminal prompts disabled", fun report -> Auth_required report);
        ("Permission denied", fun report -> Auth_required report);
        ("Host key verification failed", fun report -> Auth_required report);
        ("[rejected]", fun report -> Rejected_push report);
        ("non-fast-forward", fun report -> Rejected_push report);
        ("[remote rejected]", fun report -> Rejected_push report);
        ("would be overwritten", fun report -> Uncommitted_changes report);
      ]
      (run root arguments)
  in
  let overwriting outcome = classified [ ("would be overwritten", fun report -> Uncommitted_changes report) ] outcome in
  let head () = Result.map (fun output -> String.trim output) (run root [ "rev-parse"; "--short"; "HEAD" ]) in
  let staged_anything () =
    match call root [ "diff"; "--cached"; "--quiet" ] with
    | Ok (Unix.WEXITED 1, _, _) -> `Staged
    | Ok _ | Error _ -> ( match underway root with Some Merging -> `Staged | Some Rebasing | None -> `Clean)
  in
  let most_shown = 524_288 in
  let texts before after =
    let shape text = if String.length text > most_shown then `Large else if String.contains text '\000' then `Binary else `Text in
    match (shape before, shape after) with `Large, _ | _, `Large -> Large | `Binary, _ | _, `Binary -> Binary | `Text, `Text -> Shown { before; after }
  in
  let shown revision path = Result.value ~default:"" (run root [ "show"; revision ^ ":" ^ path ]) in
  let current_or_head () = Result.value ~default:"HEAD" (Result.map String.trim (run root [ "symbolic-ref"; "-q"; "--short"; "HEAD" ])) in
  [
    Tool.typed ~name:"git_status" ~answer:status_answer_jsonschema
      ~about:"The current branch, its upstream with commits ahead and behind, and the changed files of the working tree."
      Reads Derived.nothing status_answer_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun output ->
               let headed line =
                 let header = String.sub line 3 (String.length line - 3) in
                 let tracking name rest =
                   let counted word =
                     List.find_map
                       (fun part ->
                         match String.split_on_char ' ' (String.trim part) with [ found; count ] when found = word -> int_of_string_opt count | _ -> None)
                       (String.split_on_char ',' (String.map (function '[' | ']' -> ' ' | other -> other) rest))
                   in
                   {
                     name;
                     state = Option.fold ~none:Tracking ~some:(fun _ -> Gone) (position rest "[gone]");
                     ahead = Option.value ~default:0 (counted "ahead");
                     behind = Option.value ~default:0 (counted "behind");
                   }
                 in
                 match header with
                 | unborn when String.starts_with ~prefix:"No commits yet on " unborn ->
                     { branch = String.sub unborn 18 (String.length unborn - 18); head = Unborn; upstream = None; files = [] }
                 | "HEAD (no branch)" -> { branch = "HEAD"; head = Detached; upstream = None; files = [] }
                 | attached ->
                     Option.fold
                       ~none:{ branch = attached; head = Attached; upstream = None; files = [] }
                       ~some:(fun dots ->
                         let rest = String.sub attached (dots + 3) (String.length attached - dots - 3) in
                         let name, counts =
                           Option.fold ~none:(rest, "")
                             ~some:(fun space -> (String.sub rest 0 space, String.sub rest space (String.length rest - space)))
                             (String.index_opt rest ' ')
                         in
                         { branch = String.sub attached 0 dots; head = Attached; upstream = Some (tracking name counts); files = [] })
                       (position attached "...")
               in
               let head, files =
                 List.fold_left
                   (fun (head, files) line ->
                     if String.starts_with ~prefix:"## " line then (headed line, files)
                     else
                       let path =
                         let raw = String.sub line 3 (String.length line - 3) in
                         Option.fold ~none:raw ~some:(fun i -> String.sub raw (i + 4) (String.length raw - i - 4)) (position raw " -> ")
                       in
                       let entry status staged : changed = { path; status; staged } in
                       let named = function 'A' -> Added | 'D' -> Deleted | 'R' -> Renamed | _ -> Modified in
                       let entries =
                         match (line.[0], line.[1]) with
                         | '?', _ -> [ entry Untracked No ]
                         | 'U', _ | _, 'U' | 'A', 'A' | 'D', 'D' -> [ entry Conflicted No ]
                         | index, worktree ->
                             List.filter_map
                               (fun (code, staged) -> if code = ' ' then None else Some (entry (named code) staged))
                               [ (index, Yes); (worktree, No) ]
                       in
                       (head, List.rev_append entries files))
                   ({ branch = ""; head = Attached; upstream = None; files = [] }, [])
                   (lines output)
               in
               { head with files = List.rev files })
             (run root [ "status"; "--porcelain=v1"; "-b"; "-uall" ])));
    Tool.typed ~name:"git_log" ~answer:log_answer_jsonschema ~about:"The latest commits of the current branch." Reads
      { schema = log_jsonschema; of_json = log_of_json } log_answer_to_json (fun { limit } ->
        Result.map_error failure
          (Result.map
             (fun output -> ({ commits = commits output } : log_answer))
             (run root [ "log"; "-n"; string_of_int (Derived.Number.value ~default:20 limit); "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s" ])));
    Tool.typed ~name:"git_diff" ~answer:file_pair_jsonschema ~about:"A file as in the last commit and as in the working tree." Reads
      { schema = diff_jsonschema; of_json = diff_of_json } file_pair_to_json (fun { path } ->
        Result.map_error failure
          (Result.map
             (fun path ->
               let before = Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ]) in
               let after = match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with exception Sys_error _ -> "" | text -> text in
               file_pair path before after)
             (Files.inside path)));
    Tool.typed ~name:"git_branches" ~answer:branches_answer_jsonschema ~about:"The local branches, the current one, and the remote branches." Reads
      Derived.nothing branches_answer_to_json (fun () ->
        Result.map_error failure
          (Result.bind
             (run root [ "branch"; "--list" ])
             (fun output ->
               Result.map
                 (fun remote ->
                   let branches = lines output in
                   let current = List.find_opt (String.starts_with ~prefix:"* ") branches in
                   {
                     current = Option.fold ~none:"" ~some:(fun b -> String.sub b 2 (String.length b - 2)) current;
                     branches = List.map (fun b -> String.trim (String.sub b 2 (String.length b - 2))) branches;
                     remotes = List.filter (fun name -> position name "/HEAD" = None) (List.map String.trim (lines remote));
                   })
                 (run root [ "branch"; "--remotes"; "--format=%(refname:short)" ]))));
    Tool.typed ~name:"git_diff_staged" ~answer:file_pair_jsonschema ~about:"A file as in the last commit and as in the index (what the commit will hold)."
      Reads { schema = diff_jsonschema; of_json = diff_of_json } file_pair_to_json (fun { path } ->
        Result.map_error failure
          (Result.map
             (fun path ->
               file_pair path (Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ])) (Result.value ~default:"" (run root [ "show"; ":" ^ path ])))
             (Files.inside path)));
    Tool.typed ~name:"git_hunks" ~answer:hunks_answer_jsonschema
      ~about:
        "The hunks of a file's unstaged changes (index to working tree), or of its staged ones (last commit to index). Each line's kind is context, added or \
         removed." Reads { schema = hunks_jsonschema; of_json = hunks_of_json } hunks_answer_to_json (fun { path; staged } ->
        Result.map_error failure
          (Result.bind (Files.inside path) (fun path ->
               let side = Derived.Flag.fold ~on:`Staged ~off:`Unstaged staged in
               Result.map
                 (fun (patch : Patch.t) -> { path; staged = side = `Staged; hunks = List.mapi Hunk.numbered patch.hunks })
                 (changes side ~context:3 path))));
    Tool.typed ~name:"git_changes" ~answer:changes_answer_jsonschema
      ~about:
        "The working tree's changes file by file, each side apart: the staged one (last commit to index) and the unstaged one (index to working tree), with \
         its hunks as git_hunks numbers them and the file's text on both ends of the side. Files past the limit come with their status only." Reads
      { schema = changes_jsonschema; of_json = changes_of_json } changes_answer_to_json (fun { limit = given_limit } ->
        let limit = Derived.Number.value ~default:40 given_limit in
        let built path =
          let rec within kept = function
            | [] | [ _ ] -> None
            | (("_build" | "node_modules") as folder) :: _ -> Some (String.concat "/" (List.rev (folder :: kept)) ^ "/")
            | segment :: rest -> within (segment :: kept) rest
          in
          within [] (String.split_on_char '/' path)
        in
        let untracked output =
          List.filter_map
            (fun record -> if String.length record > 3 && record.[0] = '?' then Some (String.sub record 3 (String.length record - 3)) else None)
            (String.split_on_char '\000' output)
        in
        let collapsed =
          List.filter_map
            (fun path -> if String.ends_with ~suffix:"/" path then Option.map (fun folder -> (path, folder)) (built (path ^ "x")) else None)
            (Result.fold ~ok:untracked ~error:(fun _ -> []) (run root [ "status"; "--porcelain=v1"; "-z"; "-unormal" ]))
        in
        Result.map_error failure
          (Result.map
             (fun output ->
               let kept, dropped =
                 List.partition_map
                   (fun record ->
                     match String.length record > 3 && record.[0] = '?' with
                     | false -> Either.Left record
                     | true -> Option.fold ~none:(Either.Left record) ~some:Either.right (built (String.sub record 3 (String.length record - 3))))
                   (String.split_on_char '\000' output)
               in
               let output = String.concat "\000" kept and left_out = List.sort_uniq compare (List.map snd collapsed @ dropped) in
               let rec records = function
                 | record :: rest when String.length record > 3 -> (
                     let entry = (record.[0], record.[1], String.sub record 3 (String.length record - 3)) in
                     match (record.[0], rest) with ('R' | 'C'), _ :: renamed -> entry :: records renamed | _ -> entry :: records rest)
                 | _ :: rest -> records rest
                 | [] -> []
               in
               let worktree path =
                 let start channel = In_channel.really_input_string channel (Int64.to_int (Int64.min (In_channel.length channel) (Int64.of_int (most_shown + 1)))) in
                 match In_channel.with_open_bin (Filename.concat root path) start with exception Sys_error _ -> "" | text -> Option.value ~default:"" text
               in
               let size path = match Unix.stat (Filename.concat root path) with exception Unix.Unix_error _ -> 0 | stat -> stat.st_size in
               let side kind ~detailed path before after =
                 match detailed with
                 | `Omitted -> { hunks = []; texts = Omitted }
                 | `Detailed ->
                     let hunks =
                       Result.fold ~ok:(fun (patch : Patch.t) -> List.mapi Hunk.numbered patch.hunks) ~error:(fun _ -> []) (changes kind ~context:3 path)
                     in
                     { hunks; texts = texts (before ()) (after ()) }
               in
               let status index tree =
                 match (index, tree) with
                 | '?', _ -> Untracked
                 | 'U', _ | _, 'U' | 'A', 'A' | 'D', 'D' -> Conflicted
                 | 'A', _ | _, 'A' -> Added
                 | 'D', _ | _, 'D' -> Deleted
                 | 'R', _ | _, 'R' -> Renamed
                 | _ -> Modified
               in
               let files =
                 List.mapi
                   (fun at (index, tree, path) ->
                     let detailed = if at < limit then `Detailed else `Omitted in
                     let named = status index tree in
                     let staged =
                       match (named, index) with
                       | (Untracked | Conflicted), _ | _, ' ' -> None
                       | _ -> Some (side `Staged ~detailed path (fun () -> shown "HEAD" path) (fun () -> shown "" path))
                     in
                     let unstaged =
                       match (named, tree) with
                       | Conflicted, _ -> None
                       | Untracked, _ when size path > most_shown -> Some { hunks = []; texts = Large }
                       | Untracked, _ -> Some (side `Unstaged ~detailed path (fun () -> "") (fun () -> worktree path))
                       | _, ' ' -> None
                       | _ -> Some (side `Unstaged ~detailed path (fun () -> shown "" path) (fun () -> worktree path))
                     in
                     { path; status = named; staged; unstaged })
                   (List.sort (fun (_, _, a) (_, _, b) -> compare a b) (records (String.split_on_char '\000' output)))
               in
               { branch = current_or_head (); files; left_out })
             (run root ([ "status"; "--porcelain=v1"; "-z"; "-uall"; "--"; "." ] @ List.map (fun (untracked, _) -> ":(exclude)" ^ untracked) collapsed))));
    Tool.typed ~name:"git_incoming" ~answer:incoming_answer_jsonschema
      ~about:
        "Local branches with commits the current branch lacks, only those named or under a prefix when asked: how many commits, the commit they forked from it \
         at, and the files they change since then." Reads { schema = incoming_jsonschema; of_json = incoming_of_json } incoming_answer_to_json
      (fun { prefix = given_prefix; branches = named } ->
        let prefix = Option.value ~default:"" given_prefix in
        let wanted name = String.starts_with ~prefix name && Option.fold ~none:true ~some:(List.mem name) named in
        let into = current_or_head () in
        let counted =
          match run root [ "for-each-ref"; "--format=%(refname:short)%09%(ahead-behind:HEAD)"; "refs/heads" ] with
          | Ok output ->
              Ok
                (List.filter_map
                   (fun line ->
                     match String.split_on_char '\t' line with
                     | [ name; counts ] -> Option.map (fun ahead -> (name, ahead)) (int_of_string_opt (List.hd (String.split_on_char ' ' counts)))
                     | _ -> None)
                   (lines output))
          | Error _ ->
              Result.map
                (fun output ->
                  List.filter_map
                    (fun name ->
                      Option.map
                        (fun ahead -> (name, ahead))
                        (Option.bind
                           (Result.to_option (run root [ "rev-list"; "--count"; "HEAD.." ^ name ]))
                           (fun text -> int_of_string_opt (String.trim text))))
                    (List.filter wanted (List.map String.trim (lines output))))
                (run root [ "branch"; "--list"; "--format=%(refname:short)" ])
        in
        Result.map_error failure
          (Result.map
             (fun counts ->
               {
                 branch = into;
                 incoming =
                   List.filter_map
                     (fun (name, ahead) ->
                       match run root [ "merge-base"; "HEAD"; name ] with
                       | Ok base ->
                           let base = String.trim base in
                           Some
                             {
                               name;
                               ahead;
                               base;
                               files = name_status (Result.value ~default:"" (run root [ "diff"; "--name-status"; "-z"; "-M"; base; name; "--" ]));
                             }
                       | Error _ -> None)
                     (List.filter (fun (name, ahead) -> ahead > 0 && name <> into && wanted name) counts);
               })
             counted));
    Tool.typed ~name:"git_preview"
      ~about:
        "What merging a branch into the current one brings: the commit they forked at, the files the branch changes since then, and each file as there and as \
         on the branch." Reads { schema = preview_jsonschema; of_json = preview_of_json } preview_answer_to_json (fun { branch = given_branch } ->
        Result.map_error failure
          (Result.bind (branch given_branch) (fun name ->
               Result.bind
                 (run root [ "merge-base"; "HEAD"; name ])
                 (fun base ->
                   let base = String.trim base in
                   Result.map
                     (fun output ->
                       let ahead =
                         Option.value ~default:0
                           (int_of_string_opt (String.trim (Result.value ~default:"0" (run root [ "rev-list"; "--count"; "HEAD.." ^ name ]))))
                       in
                       let files =
                         List.map (fun ({ path; status } : entry) -> { path; status; texts = texts (shown base path) (shown name path) }) (name_status output)
                       in
                       { branch = name; into = current_or_head (); base; ahead; files })
                     (run root [ "diff"; "--name-status"; "-z"; "-M"; base; name; "--" ])))));
    Tool.typed ~name:"git_stage_hunk" ~about:"Stage one hunk of a file's unstaged changes (git apply --cached)." Changes
      { schema = stage_hunk_jsonschema; of_json = stage_hunk_of_json } at_hunk_to_json (fun hunk -> on_hunk hunk `Unstaged (fun path text -> applied path text [ "--cached" ]));
    Tool.typed ~name:"git_unstage_hunk" ~about:"Take one hunk of a file's staged changes out of the index (git apply --cached --reverse)." Changes
      { schema = stage_hunk_jsonschema; of_json = stage_hunk_of_json } at_hunk_to_json (fun hunk -> on_hunk hunk `Staged (fun path text -> applied path text [ "--cached"; "--reverse" ]));
    Tool.typed ~name:"git_discard_hunk"
      ~about:"Drop one hunk of a file's unstaged changes from the working tree; the file goes to the trash in .teaide/trash first." Changes
      { schema = stage_hunk_jsonschema; of_json = stage_hunk_of_json } at_hunk_to_json (fun hunk -> on_hunk hunk `Unstaged (fun path text ->
            let full = Filename.concat root path in
            match (In_channel.with_open_bin full In_channel.input_all, (Unix.stat full).st_perm) with
            | exception Sys_error report -> Error (`Files (Files.Unreadable { path; report }))
            | exception Unix.Unix_error (error, _, _) -> Error (`Files (Files.Unreadable { path; report = Unix.error_message error }))
            | kept, permissions ->
                Result.bind (Files.trash root path) (fun _ ->
                    match
                      Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] permissions full (fun channel ->
                          Out_channel.output_string channel kept)
                    with
                    | exception Sys_error report -> Error (`Files (Files.Unwritable { path; report }))
                    | () -> applied path text [ "--reverse" ])));
    Tool.typed ~name:"git_line_changes" ~about:"Gutter marks for an editor: the lines of a file added, modified or deleted against the index."
      Reads { schema = diff_jsonschema; of_json = diff_of_json } line_changes_answer_to_json (fun { path } ->
        Result.map_error failure
          (Result.bind (Files.inside path) (fun path ->
               Result.map
                 (fun (patch : Patch.t) ->
                   let mark kind first last (hunk : Hunk.t) = { kind; start = first; end_ = last; removed = hunk.before.count } in
                   {
                     path;
                     changes =
                       List.map
                         (fun (hunk : Hunk.t) ->
                           match (hunk.before.count, hunk.after.count) with
                           | 0, added -> mark Added hunk.after.start (hunk.after.start + added - 1) hunk
                           | _, 0 -> mark Deleted hunk.after.start hunk.after.start hunk
                           | _, changed -> mark Modified hunk.after.start (hunk.after.start + changed - 1) hunk)
                         patch.hunks;
                   })
                 (changes `Unstaged ~context:0 path))));
    Tool.typed ~name:"git_stage" ~about:"Add files to the index (git add)." Changes { schema = stage_jsonschema; of_json = stage_of_json } chosen_to_json
      (fun { paths } -> on_paths paths [ "add"; "--all" ]);
    Tool.typed ~name:"git_unstage" ~about:"Take files out of the index without touching the working tree." Changes
      { schema = stage_jsonschema; of_json = stage_of_json } chosen_to_json (fun { paths } -> on_paths paths [ "restore"; "--staged" ]);
    Tool.typed ~name:"git_discard" ~about:"Drop the working tree's changes; the current files go to the trash in .teaide/trash first." Changes
      { schema = stage_jsonschema; of_json = stage_of_json } discard_answer_to_json (fun { paths } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* paths = chosen paths in
           let+ trashed =
             List.fold_right
               (fun path rest ->
                 let* rest = rest in
                 let* kept =
                   match Unix.lstat (Filename.concat root path) with
                   | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Ok rest
                   | _ -> Result.map (fun target -> (path, target) :: rest) (Files.trash root path)
                 in
                 match run root [ "ls-files"; "--error-unmatch"; "--"; path ] with
                 | Error _ -> Ok kept
                 | Ok _ -> Result.map (fun _ -> kept) (run root [ "restore"; "--"; path ]))
               paths (Ok [])
           in
           { paths; trash = List.map (fun (path, target) -> { path; trash = target }) trashed }));
    Tool.typed ~name:"git_commit"
      ~about:"Commit the index with a message; amend rewrites the last commit (an empty message keeps its message), signoff adds a Signed-off-by line." Changes
      { schema = commit2_jsonschema; of_json = commit2_of_json } commit_answer_to_json (fun { message = given_message; amend; signoff = given_signoff } ->
        let message = String.trim given_message in
        let signoff = Derived.Flag.fold ~on:[ "--signoff" ] ~off:[] given_signoff in
        let committed =
          match (Derived.Flag.fold ~on:`Amend ~off:`Fresh amend, message, staged_anything ()) with
          | `Fresh, "", _ -> Error (`Git Empty_message)
          | `Fresh, _, `Clean -> Error (`Git Nothing_to_commit)
          | `Fresh, message, `Staged -> run root ([ "commit"; "-m"; message ] @ signoff)
          | `Amend, message, _ -> (
              match run root [ "rev-parse"; "-q"; "--verify"; "HEAD" ] with
              | Error _ -> Error (`Git Nothing_to_amend)
              | Ok _ -> run root ([ "commit"; "--amend" ] @ (if message = "" then [ "--no-edit" ] else [ "-m"; message ]) @ signoff))
        in
        Result.map_error failure
          (Result.bind committed (fun _ ->
               Result.bind
                 (run root [ "log"; "-1"; "--format=%h%x1f%s" ])
                 (fun output ->
                   match String.split_on_char '\x1f' (String.trim output) with [ hash; subject ] -> Ok { hash; subject } | _ -> Error (`Git Committed_unread)))));
    Tool.typed ~name:"git_checkout" ~about:"Switch to a branch." Changes { schema = checkout_jsonschema; of_json = checkout_of_json } checkout_answer_to_json
      (fun { branch = given_branch } ->
        Result.map_error failure
          (Result.bind (branch given_branch) (fun name -> Result.map (fun _ : checkout_answer -> { branch = name }) (overwriting (run root [ "switch"; name ])))));
    Tool.typed ~name:"git_create_branch" ~about:"Create a branch at the current commit and switch to it." Changes
      { schema = create_branch_jsonschema; of_json = create_branch_of_json } checkout_answer_to_json (fun { name = given_name } ->
        Result.map_error failure (Result.bind (branch given_name) (fun name -> Result.map (fun _ : checkout_answer -> { branch = name }) (run root [ "switch"; "-c"; name ]))));
    Tool.typed ~name:"git_branch_create" ~about:"Create a branch without switching to it, at a commit or at the current one." Changes
      { schema = branch_create_jsonschema; of_json = branch_create_of_json } branch_create_answer_to_json (fun { name = given_name; from } ->
        Result.map_error failure
          (Result.bind (branch given_name) (fun name ->
               Result.bind (Option.fold ~none:(Ok "HEAD") ~some:commit from) (fun start ->
                   match run root [ "rev-parse"; "-q"; "--verify"; "refs/heads/" ^ name ] with
                   | Ok _ -> Error (`Git (Branch_exists name))
                   | Error _ -> Result.map (fun _ : branch_create_answer -> { branch = name; from = start }) (run root [ "branch"; name; start ])))));
    Tool.typed ~name:"git_branch_delete" ~about:"Delete a local branch; force deletes it even when its commits are merged nowhere." Changes
      { schema = branch_delete_jsonschema; of_json = branch_delete_of_json } checkout_answer_to_json (fun { name = given_name; force } ->
        Result.map_error failure
          (Result.bind (branch given_name) (fun name ->
               Result.map
                 (fun _ : checkout_answer -> { branch = name })
                 (classified
                    [
                      ("not fully merged", fun _ -> Not_merged name); ("checked out", fun _ -> Checked_out name); ("used by worktree", fun _ -> Checked_out name);
                    ]
                    (run root [ "branch"; Derived.Flag.fold ~on:"-D" ~off:"-d" force; name ])))));
    Tool.typed ~name:"git_branch_rename" ~about:"Rename a branch, the current one by default." Changes
      { schema = branch_rename_jsonschema; of_json = branch_rename_of_json } branch_rename_answer_to_json (fun { name = given_name; to_ } ->
        Result.map_error failure
          (Result.bind (branch to_) (fun target ->
               Result.bind
                 (Option.fold ~none:(current ()) ~some:branch given_name)
                 (fun name ->
                   Result.map
                     (fun _ -> { from = name; branch = target })
                     (classified [ ("already exists", fun _ -> Branch_exists target) ] (run root [ "branch"; "-m"; name; target ]))))));
    Tool.typed ~name:"git_merge" ~about:"Merge a branch into the current one; conflicts stop it with merge_conflict until they are resolved." Changes
      { schema = merge_jsonschema; of_json = merge_of_json } merge_answer_to_json (fun { branch } ->
        Result.map_error failure
          (Result.bind (commit branch) (fun name ->
               Result.bind
                 (settled root Merging (overwriting (run root [ "merge"; "--no-edit"; name ])))
                 (fun output -> Result.map (fun hash -> { output = String.trim output; head = hash }) (head ())))));
    Tool.typed ~name:"git_rebase" ~about:"Replay the current branch's commits onto another; conflicts stop it with merge_conflict until they are resolved."
      Changes { schema = rebase_jsonschema; of_json = rebase_of_json } merge_answer_to_json (fun { onto } ->
        Result.map_error failure
          (Result.bind (commit onto) (fun onto ->
               Result.bind
                 (settled root Rebasing (overwriting (run root [ "rebase"; onto ])))
                 (fun output -> Result.map (fun hash -> { output = String.trim output; head = hash }) (head ())))));
    Tool.typed ~name:"git_conflicts" ~answer:conflicts_answer_jsonschema ~about:"The merge or rebase in progress and its conflicted files, with how many conflict regions each holds."
      Reads Derived.nothing conflicts_answer_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun paths ->
               let regions path =
                 match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with
                 | exception Sys_error _ -> 0
                 | text -> List.length (List.filter (String.starts_with ~prefix:"<<<<<<<") (String.split_on_char '\n' text))
               in
               {
                 operation = (match underway root with Some Merging -> Merge | Some Rebasing -> Rebase | None -> Nothing);
                 files = List.map (fun path -> { path; language = Files.language path; regions = regions path }) paths;
               })
             (conflicted root)));
    Tool.typed ~name:"git_resolve"
      ~about:"Resolve a conflicted file: take ours, theirs, or both sides of every region, or mark it resolved after editing it by hand; then stage it." Changes
      { schema = resolve_jsonschema; of_json = resolve_of_json } resolve_answer_to_json (fun { path; choice } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* path = Files.inside path in
           let* paths = conflicted root in
           let full = Filename.concat root path in
           let read () =
             match In_channel.with_open_bin full In_channel.input_all with
             | exception Sys_error report -> Error (`Files (Files.Unreadable { path; report }))
             | text -> Ok text
           in
           let* () =
             match (List.find_opt (String.equal path) paths, choice) with
             | None, _ -> Error (`Git (Not_conflicted path))
             | Some _, Ours -> Result.map ignore (run root [ "checkout"; "--ours"; "--"; path ])
             | Some _, Theirs -> Result.map ignore (run root [ "checkout"; "--theirs"; "--"; path ])
             | Some _, Both -> (
                 let* text = read () in
                 let _, kept =
                   List.fold_left
                     (fun (side, kept) row ->
                       match (side, row) with
                       | `Outside, row when String.starts_with ~prefix:"<<<<<<<" row -> (`Ours, kept)
                       | `Ours, row when String.starts_with ~prefix:"|||||||" row -> (`Base, kept)
                       | (`Ours | `Base), row when String.starts_with ~prefix:"=======" row -> (`Theirs, kept)
                       | `Theirs, row when String.starts_with ~prefix:">>>>>>>" row -> (`Outside, kept)
                       | `Base, _ -> (side, kept)
                       | (`Outside | `Ours | `Theirs), row -> (side, row :: kept))
                     (`Outside, []) (String.split_on_char '\n' text)
                 in
                 match Out_channel.with_open_bin full (fun channel -> Out_channel.output_string channel (String.concat "\n" (List.rev kept))) with
                 | exception Sys_error report -> Error (`Files (Files.Unwritable { path; report }))
                 | () -> Ok ())
             | Some _, Resolved -> (
                 let* text = read () in
                 match List.find_opt (String.starts_with ~prefix:"<<<<<<<") (String.split_on_char '\n' text) with
                 | Some _ -> Error (`Git (Markers_left path))
                 | None -> Ok ())
           in
           let+ _ = run root [ "add"; "--"; path ] in
           { path; choice }));
    Tool.typed ~name:"git_continue" ~about:"Go on with the merge or rebase in progress once its conflicts are resolved."
      Changes Derived.nothing merge_answer_to_json (fun () ->
        Result.map_error failure
          (match underway root with
          | None -> Error (`Git Nothing_in_progress)
          | Some operation ->
              Result.bind (conflicted root) (function
                | _ :: _ as paths -> Error (`Git (Merge_conflict { operation; paths }))
                | [] ->
                    Result.bind
                      (settled root operation
                         (match operation with
                         | Merging -> run root [ "commit"; "--no-edit"; "--cleanup=strip" ]
                         | Rebasing -> run root [ "rebase"; "--continue" ]))
                      (fun output -> Result.map (fun hash -> { output = String.trim output; head = hash }) (head ())))));
    Tool.typed ~name:"git_abort" ~about:"Give up the merge or rebase in progress and go back to where it started." Changes Derived.nothing said_to_json
      (fun () ->
        Result.map_error failure
          (match underway root with
          | None -> Error (`Git Nothing_in_progress)
          | Some Merging -> Result.bind (run root [ "merge"; "--abort" ]) said
          | Some Rebasing -> Result.bind (run root [ "rebase"; "--abort" ]) said));
    Tool.typed ~name:"git_fetch" ~about:"Download the remotes' new commits and branches (git fetch --all --prune)." Changes Derived.nothing fetch_answer_to_json
      (fun () ->
        Result.map_error failure
          (Result.bind (remotes ()) (fun (_, names) ->
               Result.map (fun output -> { remotes = names; output = String.trim output }) (networked [ "fetch"; "--all"; "--prune" ]))));
    Tool.typed ~name:"git_pull" ~about:"Fetch the upstream and merge it into the current branch; conflicts stop it with merge_conflict."
      Changes Derived.nothing said_to_json (fun () ->
        Result.map_error failure
          (let open Result.Syntax in
           let* _ = remotes () in
           let* name = current () in
           let* _ = upstream name in
           let* output = settled root Merging (networked [ "pull"; "--no-rebase"; "--no-edit" ]) in
           said output));
    Tool.typed ~name:"git_push"
      ~about:"Push the current branch to its upstream; a branch without one is published to origin (or the only remote) and tracks it."
      Changes Derived.nothing push_answer_to_json (fun () ->
        Result.map_error failure
          (let open Result.Syntax in
           let* first, names = remotes () in
           let* name = current () in
           let target =
             match upstream name with
             | Ok _ -> [ "push" ]
             | Error _ -> [ "push"; "--set-upstream"; (if List.mem "origin" names then "origin" else first); name ]
           in
           let+ output = networked target in
           { branch = name; output = String.trim output }));
    Tool.typed ~name:"git_remotes" ~answer:remotes_answer_jsonschema ~about:"The remotes with the URL each fetches from." Reads Derived.nothing remotes_answer_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun output ->
               {
                 remotes =
                   List.filter_map
                     (fun line ->
                       match String.split_on_char '\t' line with
                       | [ name; rest ] when String.ends_with ~suffix:"(fetch)" rest ->
                           Some { name; url = String.trim (String.sub rest 0 (String.length rest - 7)) }
                       | _ -> None)
                     (lines output);
               })
             (run root [ "remote"; "-v" ])));
    Tool.typed ~name:"git_checkout_pull_request"
      ~about:"Fetch a pull request's head (refs/pull/N/head) from a remote into a local branch and switch to it, as gh pr checkout does." Changes
      { schema = checkout_pull_request_jsonschema; of_json = checkout_pull_request_of_json } checkout_pull_request_answer_to_json
      (fun { number = Number number; branch = given_branch; remote = given_remote } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* name = branch given_branch in
           let* first, names = remotes () in
           let remote = Option.value ~default:(if List.mem "origin" names then "origin" else first) given_remote in
           let tracking = Printf.sprintf "refs/remotes/%s/pull/%d" remote number in
           let name = Printf.sprintf "pr/%d/%s" number name in
           let* () = if List.mem remote names then Ok () else Error (`Git (Unknown_remote remote)) in
           let* _ = networked [ "fetch"; "--"; remote; Printf.sprintf "+refs/pull/%d/head:%s" number tracking ] in
           let* _ = overwriting (run root [ "switch"; "-C"; name; tracking ]) in
           let+ commit = head () in
           { branch = name; number; remote; head = commit }));

    Tool.typed ~name:"git_tags" ~answer:tags_answer_jsonschema ~about:"The tags, newest first, with the commit each points at." Reads Derived.nothing tags_answer_to_json (fun () ->
        Result.map_error failure
          (Result.map
             (fun output ->
               {
                 tags =
                   List.filter_map
                     (fun line -> match String.split_on_char '\x1f' line with [ name; hash; date; subject ] -> Some { name; hash; date; subject } | _ -> None)
                     (lines output);
               })
             (run root
                [
                  "for-each-ref";
                  "--sort=-creatordate";
                  "--format=%(refname:short)%1f%(if)%(*objectname)%(then)%(*objectname:short)%(else)%(objectname:short)%(end)%1f%(creatordate:relative)%1f%(subject)";
                  "refs/tags";
                ])));
    Tool.typed ~name:"git_tag_create" ~about:"Tag a commit, the current one by default; a message makes an annotated tag." Changes
      { schema = tag_create_jsonschema; of_json = tag_create_of_json } tag_create_answer_to_json
      (fun { name = given_name; hash = given_hash; message = given_message } ->
        Result.map_error failure
          (let open Result.Syntax in
           let* name = named (fun name -> Bad_tag name) given_name in
           let* target = Option.fold ~none:(Ok "HEAD") ~some:commit given_hash in
           match run root [ "rev-parse"; "-q"; "--verify"; "refs/tags/" ^ name ] with
           | Ok _ -> Error (`Git (Tag_exists name))
           | Error _ ->
               let annotated =
                 Option.fold ~none:[]
                   ~some:(fun message -> [ "-a"; "--cleanup=verbatim"; "-m"; message ])
                   (Option.bind given_message (fun message -> if String.trim message = "" then None else Some message))
               in
               let* _ = run root ([ "tag" ] @ annotated @ [ name; target ]) in
               let+ hash = run root [ "rev-parse"; "--short"; target ^ "^{commit}" ] in
               { tag = name; hash = String.trim hash }));

    Tool.typed ~name:"git_graph" ~answer:graph_answer_jsonschema ~about:"The commit graph of every branch and tag, newest first, each commit with its parents and the lane it is drawn in."
      Reads { schema = graph_jsonschema; of_json = graph_of_json } graph_answer_to_json (fun { limit } ->
        Result.map_error failure
          (Result.map
             (fun output ->
               let rows =
                 List.filter_map
                   (fun line ->
                     match String.split_on_char '\x1f' line with
                     | [ hash; parents; author; date; decorations; subject ] ->
                         Some (hash, List.filter (fun parent -> parent <> "") (String.split_on_char ' ' parents), author, date, decorations, subject)
                     | _ -> None)
                   (lines output)
               in
               let _, placed =
                 List.fold_left
                   (fun (slots, placed) (hash, parents, _, _, _, _) ->
                     let lane =
                       Option.value
                         ~default:(Option.value ~default:(List.length slots) (List.find_index Option.is_none slots))
                         (List.find_index (( = ) (Some hash)) slots)
                     in
                     let widened = slots @ List.init (max 0 (lane + 1 - List.length slots)) (fun _ -> None) in
                     let continued = List.mapi (fun at slot -> if at = lane then List.nth_opt parents 0 else if slot = Some hash then None else slot) widened in
                     let joined =
                       List.fold_left
                         (fun slots parent ->
                           Option.fold
                             ~none:
                               (Option.fold ~none:(slots @ [ Some parent ])
                                  ~some:(fun free -> List.mapi (fun at slot -> if at = free then Some parent else slot) slots)
                                  (List.find_index Option.is_none slots))
                             ~some:(fun _ -> slots)
                             (List.find_index (( = ) (Some parent)) slots))
                         continued
                         (List.filteri (fun at _ -> at > 0) parents)
                     in
                     let trimmed = List.rev (List.drop_while Option.is_none (List.rev joined)) in
                     (trimmed, lane :: placed))
                   ([], []) rows
               in
               {
                 commits =
                   List.map2
                     (fun (hash, parents, author, date, decorations, subject) lane -> { hash; parents; refs = refs decorations; author; date; subject; lane })
                     rows (List.rev placed);
               })
             (run root
                [
                  "log";
                  "--topo-order";
                  "--branches";
                  "--tags";
                  "--remotes";
                  "HEAD";
                  "-n";
                  string_of_int (Derived.Number.value ~default:100 limit);
                  "--format=%h%x1f%p%x1f%an%x1f%ar%x1f%D%x1f%s";
                ])));
    Tool.typed ~name:"git_hotspots" ~answer:hotspots_answer_jsonschema
      ~about:
        "Files that change often and are large, where bugs and conflicts gather: the commits that touched each file (churn), its lines now, and score = \
         commits × lines, highest first." Reads { schema = hotspots_jsonschema; of_json = hotspots_of_json } hotspots_answer_to_json (fun { since; limit } ->
        Result.map_error failure
          (Result.map
             (fun output ->
               let counts = Hashtbl.create 256 in
               List.iter (fun path -> Hashtbl.replace counts path (1 + Option.value ~default:0 (Hashtbl.find_opt counts path))) (lines output);
               let scored =
                 Hashtbl.fold
                   (fun path commits found ->
                     match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with
                     | exception Sys_error _ -> found
                     | text ->
                         let size = List.length (String.split_on_char '\n' text) - if String.ends_with ~suffix:"\n" text then 1 else 0 in
                         (path, commits, size) :: found)
                   counts []
               in
               {
                 files =
                   List.filteri
                     (fun index _ -> index < Derived.Number.value ~default:25 limit)
                     (List.map
                        (fun (path, commits, size) -> { path; commits; lines = size; score = commits * size })
                        (List.sort (fun (p1, c1, s1) (p2, c2, s2) -> compare (c2 * s2, p1) (c1 * s1, p2)) scored));
               })
             (run root ([ "log"; "--format="; "--name-only"; "--no-renames" ] @ Option.fold ~none:[] ~some:(fun since -> [ "--since=" ^ since ]) since))));
    Tool.typed ~name:"git_churn" ~answer:churn_answer_jsonschema
      ~about:
        "Where work happens, month by month: the files changed in the most commits over the period, each with its commits per month (counts line up with \
         months, oldest first, every month of the period included) and its total." Reads { schema = churn_jsonschema; of_json = churn_of_json }
      churn_answer_to_json (fun { since; limit } ->
        Result.map_error failure
          (Result.map
             (fun output ->
               let touched = touches output in
               let month day = String.sub day 0 (min 7 (String.length day)) in
               let numbered text = Scanf.sscanf_opt text "%d-%d" (fun year month -> (year * 12) + month - 1) in
               let named index = Printf.sprintf "%04d-%02d" (index / 12) ((index mod 12) + 1) in
               let months =
                 match List.filter_map (fun touch -> numbered (month touch.day)) touched with
                 | [] -> []
                 | first :: rest ->
                     let low = List.fold_left min first rest and high = List.fold_left max first rest in
                     List.init (high - low + 1) (fun offset -> named (low + offset))
               in
               let counts = Hashtbl.create 256 and totals = Hashtbl.create 256 in
               let bump table key = Hashtbl.replace table key (1 + Option.value ~default:0 (Hashtbl.find_opt table key)) in
               List.iter
                 (fun touch ->
                   List.iter
                     (fun path ->
                       bump counts (path, month touch.day);
                       bump totals path)
                     touch.files)
                 touched;
               let ranked = List.sort (fun (p1, t1) (p2, t2) -> compare (t2, p1) (t1, p2)) (List.of_seq (Hashtbl.to_seq totals)) in
               {
                 months;
                 files =
                   List.filteri
                     (fun index _ -> index < Derived.Number.value ~default:12 limit)
                     (List.map
                        (fun (path, total) ->
                          { path; total; counts = List.map (fun month -> Option.value ~default:0 (Hashtbl.find_opt counts (path, month))) months })
                        ranked);
               })
             (run root [ "log"; "--format=%x1e%cs"; "--name-only"; "--no-renames"; "--since=" ^ Option.value ~default:"1.year" since ])));
    Tool.typed ~name:"git_file_history" ~about:"The commits that changed a file, newest first, following renames." Reads
      { schema = file_history_jsonschema; of_json = file_history_of_json } file_history_answer_to_json (fun { path; limit } ->
        Result.map_error failure
          (Result.bind (Files.inside path) (fun path ->
               Result.map
                 (fun output -> { path; commits = commits output })
                 (run root
                    [ "log"; "--follow"; "-n"; string_of_int (Derived.Number.value ~default:50 limit); "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s"; "--"; path ]))));
    Tool.typed ~name:"git_compare"
      ~about:"Two commits compared: the files that differ, or with a path that file as in each."
      Reads
      { schema = compare_jsonschema; of_json = compare_of_json }
      (function `Pair pair -> file_pair_to_json pair | `Files files -> compare_answer_to_json files)
      (fun { from = given_from; to_; path = given_path } ->
        Result.map_error failure
          (Result.bind (commit given_from) (fun from ->
               Result.bind (commit to_) (fun target ->
                   match given_path with
                   | Some path ->
                       Result.map
                         (fun path ->
                           `Pair
                             (file_pair path
                                (Result.value ~default:"" (run root [ "show"; from ^ ":" ^ path ]))
                                (Result.value ~default:"" (run root [ "show"; target ^ ":" ^ path ]))))
                         (Files.inside path)
                   | None ->
                       Result.map
                         (fun output -> `Files { from; to_ = target; files = name_status output })
                         (run root [ "diff"; "--name-status"; "-z"; "-M"; from; target; "--" ])))));
    Tool.typed ~name:"git_stash" ~about:"Put uncommitted changes aside (git stash)." Changes Derived.nothing said_to_json (fun () ->
        Result.map_error failure (Result.bind (run root [ "stash"; "push" ]) said));
    Tool.typed ~name:"git_stash_pop" ~about:"Bring back the latest changes put aside (git stash pop)." Changes Derived.nothing said_to_json (fun () ->
        Result.map_error failure (Result.bind (run root [ "stash"; "pop" ]) said));
    Tool.typed ~name:"git_blame" ~about:"Who last changed each line of a file, and in which commit." Reads { schema = diff_jsonschema; of_json = diff_of_json }
      blame_answer_to_json (fun { path } ->
        Result.map_error failure
          (Result.bind (Files.inside path) (fun path ->
               Result.map
                 (fun output ->
                   let authors = Hashtbl.create 16 and dates = Hashtbl.create 16 in
                   let _, rows =
                     List.fold_left
                       (fun (commit, rows) line ->
                         match (line.[0], String.index_opt line ' ') with
                         | '\t', _ ->
                             let hash, number = Option.value ~default:("", 0) commit in
                             ( commit,
                               ({
                                  line = number;
                                  hash = String.sub hash 0 (min 7 (String.length hash));
                                  author = Option.value ~default:"" (Hashtbl.find_opt authors hash);
                                  date = Option.value ~default:"" (Hashtbl.find_opt dates hash);
                                  text = String.sub line 1 (String.length line - 1);
                                }
                                 : blame_line)
                               :: rows )
                         | _, Some space -> (
                             let key = String.sub line 0 space and value = String.sub line (space + 1) (String.length line - space - 1) in
                             let hash = Option.fold ~none:"" ~some:fst commit in
                             match (key, String.split_on_char ' ' value) with
                             | "author", _ ->
                                 Hashtbl.replace authors hash value;
                                 (commit, rows)
                             | "author-time", _ ->
                                 let t = Unix.gmtime (Option.value ~default:0. (Float.of_string_opt value)) in
                                 Hashtbl.replace dates hash (Printf.sprintf "%04d-%02d-%02d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday);
                                 (commit, rows)
                             | _, _ :: final :: _ when String.length key = 40 || String.length key = 64 ->
                                 (Some (key, Option.value ~default:0 (int_of_string_opt final)), rows)
                             | _ -> (commit, rows))
                         | _, None -> (commit, rows))
                       (None, []) (lines output)
                   in
                   { lines = List.rev rows })
                 (run root [ "blame"; "--porcelain"; "--"; path ]))));
    Tool.typed ~name:"git_owners" ~answer:owners_answer_jsonschema
      ~about:
        "Who owns a path: the CODEOWNERS file GitHub reads (.github/, the root, then docs/), its rules in file order and the lines GitHub skips, the owners of \
         the path by the last matching rule, and the ten most active authors under the path by lines added and removed (all history, no merges)." Reads
      { schema = owners_jsonschema; of_json = owners_of_json } owners_answer_to_json (fun { path = given_path } ->
        Result.map_error failure
          (Result.bind
             (Option.fold ~none:(Ok "") ~some:(function "" -> Ok "" | path -> Files.inside path) given_path)
             (fun path ->
               let file =
                 List.find_opt
                   (fun name -> Sys.file_exists (Filename.concat root name) && not (Sys.is_directory (Filename.concat root name)))
                   [ ".github/CODEOWNERS"; "CODEOWNERS"; "docs/CODEOWNERS" ]
               in
               let codeowners =
                 Codeowners.parse
                   (Option.fold ~none:""
                      ~some:(fun name ->
                        match In_channel.with_open_bin (Filename.concat root name) In_channel.input_all with exception Sys_error _ -> "" | text -> text)
                      file)
               in
               let directory = Filename.concat root path in
               let asked =
                 if path <> "" && (not (String.ends_with ~suffix:"/" path)) && Sys.file_exists directory && Sys.is_directory directory then path ^ "/" else path
               in
               let rule = Codeowners.owners codeowners asked in
               let pattern (rule : Codeowners.rule) = Codeowners.Pattern.to_string rule.pattern in
               let owners (rule : Codeowners.rule) = List.map Codeowners.Owner.to_string rule.owners in
               Result.map
                 (fun output ->
                   let tally = Hashtbl.create 32 in
                   List.iter
                     (fun record ->
                       match lines record with
                       | header :: stats -> (
                           match String.split_on_char '\x1f' header with
                           | [ name; email ] ->
                               let counted text = Option.value ~default:0 (int_of_string_opt text) in
                               let added, removed =
                                 List.fold_left
                                   (fun (added, removed) stat ->
                                     match String.split_on_char '\t' stat with
                                     | plus :: minus :: _ -> (added + counted plus, removed + counted minus)
                                     | _ -> (added, removed))
                                   (0, 0) stats
                               in
                               let key = String.lowercase_ascii email in
                               let known, address, commits, before, after = Option.value ~default:(name, email, 0, 0, 0) (Hashtbl.find_opt tally key) in
                               Hashtbl.replace tally key (known, address, commits + 1, before + added, after + removed)
                           | _ -> ())
                       | [] -> ())
                     (String.split_on_char '\x1e' output);
                   let ranked =
                     List.sort
                       (fun (n1, e1, c1, a1, r1) (n2, e2, c2, a2, r2) -> compare (a2 + r2, c2, n1, e1) (a1 + r1, c1, n2, e2))
                       (List.of_seq (Hashtbl.to_seq_values tally))
                   in
                   {
                     file;
                     rules =
                       List.map
                         (fun (rule : Codeowners.rule) -> { pattern = pattern rule; owners = owners rule; line = rule.line })
                         (Codeowners.rules codeowners);
                     problems =
                       List.map
                         (fun (problem : Codeowners.problem) -> { line = problem.line; text = problem.text; why = Codeowners.explain problem.why })
                         (Codeowners.problems codeowners);
                     path;
                     owners = Option.fold ~none:[] ~some:owners rule;
                     rule = Option.map (fun (rule : Codeowners.rule) -> { pattern = pattern rule; line = rule.line }) rule;
                     authors =
                       List.filteri
                         (fun index _ -> index < 10)
                         (List.map (fun (name, email, commits, added, removed) -> { name; email; commits; added; removed }) ranked);
                   })
                 (run root ([ "log"; "--no-merges"; "--no-renames"; "--numstat"; "--format=%x1e%aN%x1f%aE" ] @ if path = "" then [] else [ "--"; path ])))));
    Tool.typed ~name:"git_show" ~about:"A commit: author, date, subject, parents and the files it changed." Reads
      { schema = show_jsonschema; of_json = show_of_json } show_answer_to_json (fun { hash = given_hash } ->
        Result.map_error failure
          (Result.bind (commit given_hash) (fun hash ->
               Result.bind
                 (run root [ "show"; "--no-patch"; "--format=%h%x1f%an%x1f%ar%x1f%s%x1f%p%x1f%b"; hash; "--" ])
                 (fun header ->
                   match String.split_on_char '\x1f' (String.trim header) with
                   | [ short; author; date; subject; parents; body ] ->
                       let parents = List.filter (fun parent -> parent <> "") (String.split_on_char ' ' parents) in
                       let against =
                         match parents with
                         | first :: _ -> [ "diff"; "--name-status"; "-z"; "-M"; first; hash; "--" ]
                         | [] -> [ "diff-tree"; "--root"; "--no-commit-id"; "-r"; "-M"; "--name-status"; "-z"; hash; "--" ]
                       in
                       Result.map
                         (fun changes -> { hash = short; author; date; subject; body = String.trim body; parents; files = name_status changes })
                         (run root against)
                   | _ -> Error (`Git (Unparsed_commit hash))))));
  ]

type sited = { cwd : string option [@option] [@description "The worktree of this repository it works in, as an absolute path; the project root by default"] }
[@@deriving of_json, jsonschema]

type taking = { properties : Derived.Foreign.t } [@@deriving json]

let tools root =
  let common folder =
    Option.map String.trim (Result.to_option (run folder [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]))
  in
  let properties (schema : Yojson.Basic.t) = Derived.read taking_of_json (schema :> Yojson.Safe.t) in
  List.map
    (fun (tool : Tool.t) ->
      {
        tool with
        schema =
          (match (properties tool.schema, properties sited_jsonschema) with
          | Ok own, Ok sited ->
              let properties = Derived.Foreign.of_json (Derived.Object.join (Derived.Foreign.to_json own.properties) (Derived.Foreign.to_json sited.properties)) in
              Yojson.Safe.to_basic (Derived.merged ~own:[ "properties" ] (taking_to_json { properties }) (tool.schema :> Yojson.Safe.t))
          | (Ok _ | Error _), _ -> tool.schema);
        run =
          (fun given ->
            match Derived.read sited_of_json given with
            | Error _ | Ok { cwd = None } -> tool.run given
            | Ok { cwd = Some folder } -> (
                match (common root, common folder) with
                | Some ours, Some theirs when String.equal ours theirs ->
                    Option.fold ~none:(tool.run given) ~some:(fun (there : Tool.t) -> there.run given)
                      (List.find_opt (fun (there : Tool.t) -> String.equal there.name tool.name) (tools_at folder))
                | None, _ -> tool.run given
                | Some _, (Some _ | None) -> Error { Tool.code = "not_a_worktree"; id = Named folder; text = folder ^ " is not a worktree of this repository" }));
      })
    (tools_at root)
