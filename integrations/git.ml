(** An operation that stops on conflicts until the person resolves them. *)
type operation = Merging | Rebasing

(** Why a git call failed. *)
type error =
  | Failed of { command : string list; report : string }  (** git's own complaint: its stderr, or its stdout when stderr is empty. *)
  | No_paths
  | Bad_branch of string
  | Bad_commit of string
  | Bad_tag of string
  | Empty_message
  | Committed_unread  (** The commit was made, but reading it back failed. *)
  | Unparsed_commit of string
  | Unparsed_hunk of string  (** A hunk header git wrote that does not read as one. *)
  | No_hunk of { path : string; index : int }
  | Stale_hunk of { path : string; index : int; header : string }  (** The hunk at [index] is no longer the one the caller saw. *)
  | Patch_rejected of { path : string; report : string }
  | Nothing_to_commit
  | Nothing_to_amend  (** No commit exists yet. *)
  | Detached_head
  | No_remote
  | Unknown_remote of string  (** Not one of the repository's remotes. *)
  | No_upstream of string  (** The branch tracks no remote branch. *)
  | Rejected_push of string  (** The remote refused: it has commits this branch lacks. *)
  | Auth_required of string  (** The remote wants credentials git could not supply without a prompt. *)
  | Merge_conflict of { operation : operation; paths : string list }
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
  type kind = Context | Added | Removed

  (** Whether a line ends with a newline, or is the file's unterminated last line. *)
  type ending = Newline | Unterminated

  (** One line of a hunk. *)
  type line = { kind : kind; text : string; ending : ending }

  (** Lines of a file: the first one and how many. *)
  type range = { start : int; count : int }

  (** One hunk: its [@@] header, the ranges it covers before and after, and its lines. *)
  type t = { header : string; before : range; after : range; lines : line list }

  let to_json index hunk =
    `Assoc
      [
        ("index", `Int index);
        ("header", `String hunk.header);
        ("oldStart", `Int hunk.before.start);
        ("oldLines", `Int hunk.before.count);
        ("newStart", `Int hunk.after.start);
        ("newLines", `Int hunk.after.count);
        ( "lines",
          `List
            (List.map
               (fun line ->
                 `Assoc
                   [
                     ("kind", `String (match line.kind with Context -> "context" | Added -> "added" | Removed -> "removed"));
                     ("text", `String line.text);
                   ])
               hunk.lines) );
      ]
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
    Option.map
      (fun hunk -> (hunk, String.concat "\n" (patch.head @ written hunk) ^ "\n"))
      (List.nth_opt (List.filteri (fun at _ -> at = index) patch.hunks) 0)
end

let call ?(input = "") root arguments =
  let quiet =
    [ "LC_ALL=C"; "GIT_TERMINAL_PROMPT=0"; "GIT_EDITOR=true"; "GIT_MERGE_AUTOEDIT=no" ]
    @ Option.fold ~none:[ "GIT_SSH_COMMAND=ssh -o BatchMode=yes" ] ~some:(fun _ -> []) (Sys.getenv_opt "GIT_SSH_COMMAND")
  in
  let output, entry, errors =
    Unix.open_process_args_full "git" (Array.of_list ("git" :: "-C" :: root :: arguments)) (Array.append (Array.of_list quiet) (Unix.environment ()))
  in
  output_string entry input;
  close_out entry;
  let text = In_channel.input_all output in
  let report = match String.trim (In_channel.input_all errors) with "" -> String.trim text | said -> said in
  (Unix.close_process_full (output, entry, errors), text, report)

let run ?input root arguments =
  match call ?input root arguments with
  | Unix.WEXITED 0, text, _ -> Ok text
  | _, _, report -> Error (`Git (Failed { command = arguments; report }))

let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text)

(** One commit as [git log --format=%x1e%cs --name-only] prints it: its day (YYYY-MM-DD) and the files it touched. *)
type touch = { day : string; files : string list }

let touches output =
  List.filter_map (fun record -> match lines record with day :: files -> Some { day; files } | [] -> None) (String.split_on_char '\x1e' output)
let strings names = `List (List.map (fun name -> `String name) names)

let position text fragment =
  let size = String.length fragment in
  let rec from i = if i + size > String.length text then None else if String.sub text i size = fragment then Some i else from (i + 1) in
  from 0

let refs decorations =
  List.concat_map
    (fun name ->
      match String.trim name with
      | "" -> []
      | name when String.starts_with ~prefix:"HEAD -> " name -> [ `String "HEAD"; `String (String.sub name 8 (String.length name - 8)) ]
      | name -> [ `String name ])
    (String.split_on_char ',' decorations)

let name_status output =
  let entry code path =
    let status = match code.[0] with 'A' -> "added" | 'D' -> "deleted" | 'R' -> "renamed" | 'C' -> "copied" | _ -> "modified" in
    `Assoc [ ("path", `String path); ("status", `String status) ]
  in
  let rec read = function
    | code :: first :: rest when String.length code > 0 -> (
        match (code.[0], rest) with ('R' | 'C'), renamed :: rest -> entry code renamed :: read rest | _ -> entry code first :: read rest)
    | _ -> []
  in
  `List (read (String.split_on_char '\000' output))

let conflicted root = Result.map lines (run root [ "diff"; "--name-only"; "--diff-filter=U" ])

let underway root =
  let present path = Option.map (fun _ -> path) (Result.to_option (run root [ "rev-parse"; "-q"; "--verify"; path ])) in
  let folder name =
    Option.bind (Result.to_option (run root [ "rev-parse"; "--git-path"; name ])) (fun path ->
        let path = String.trim path in
        if Sys.file_exists (if Filename.is_relative path then Filename.concat root path else path) then Some Rebasing else None)
  in
  List.find_map (fun probe -> probe ())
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
          Option.value ~default:failure
            (List.find_map (fun (fragment, error) -> Option.map (fun _ -> `Git (error report)) (position report fragment)) table)
      | failure -> failure)
    outcome

let tools root =
  let failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Git error ->
        let named operation = `String (match operation with Merging -> "merge" | Rebasing -> "rebase") in
        let code, id, text =
          match error with
          | Failed { command; report } ->
              ( "git_failed",
                `Assoc [ ("command", strings command); ("report", `String report) ],
                "git " ^ String.concat " " command ^ " failed" ^ if report = "" then "" else ": " ^ report )
          | No_paths -> ("no_paths", `Null, "Missing argument paths")
          | Bad_branch name -> ("bad_branch", `String name, "Invalid branch name: " ^ name)
          | Bad_commit name -> ("bad_commit", `String name, "Invalid commit: " ^ name)
          | Bad_tag name -> ("bad_tag", `String name, "Invalid tag name: " ^ name)
          | Empty_message -> ("empty_message", `Null, "Empty commit message")
          | Committed_unread -> ("committed_unread", `Null, "The commit was made, but reading it back failed")
          | Unparsed_commit name -> ("unparsed_commit", `String name, "Cannot read commit " ^ name)
          | Unparsed_hunk header -> ("unparsed_hunk", `String header, "Cannot read the hunk header " ^ header)
          | No_hunk { path; index } ->
              ("no_hunk", `Assoc [ ("path", `String path); ("index", `Int index) ], Printf.sprintf "No hunk %d in %s" index path)
          | Stale_hunk { path; index; header } ->
              ( "stale_hunk",
                `Assoc [ ("path", `String path); ("index", `Int index); ("header", `String header) ],
                Printf.sprintf "Hunk %d of %s changed since it was read" index path )
          | Patch_rejected { path; report } ->
              ("patch_rejected", `Assoc [ ("path", `String path); ("report", `String report) ], "The hunk no longer applies to " ^ path)
          | Nothing_to_commit -> ("nothing_to_commit", `Null, "Nothing is staged to commit")
          | Nothing_to_amend -> ("nothing_to_amend", `Null, "There is no commit to amend")
          | Detached_head -> ("detached_head", `Null, "HEAD is detached: switch to a branch first")
          | No_remote -> ("no_remote", `Null, "The repository has no remote")
          | Unknown_remote name -> ("unknown_remote", `String name, "Not a remote of this repository: " ^ name)
          | No_upstream branch -> ("no_upstream", `String branch, "The branch " ^ branch ^ " tracks no remote branch")
          | Rejected_push report -> ("rejected_push", `String report, "The remote rejected the push: pull first")
          | Auth_required report -> ("auth_required", `String report, "The remote needs credentials")
          | Merge_conflict { operation; paths } ->
              ( "merge_conflict",
                `Assoc [ ("operation", named operation); ("paths", strings paths) ],
                "Conflicts in " ^ String.concat ", " paths )
          | Uncommitted_changes report -> ("uncommitted_changes", `String report, "Local changes would be overwritten")
          | Branch_exists name -> ("branch_exists", `String name, "The branch already exists: " ^ name)
          | Tag_exists name -> ("tag_exists", `String name, "The tag already exists: " ^ name)
          | Not_merged name -> ("not_merged", `String name, "The branch is not fully merged: " ^ name)
          | Checked_out name -> ("checked_out", `String name, "The branch is checked out: " ^ name)
          | Not_conflicted path -> ("not_conflicted", `String path, "No conflict in " ^ path)
          | Markers_left path -> ("markers_left", `String path, "Conflict markers remain in " ^ path)
          | Nothing_in_progress -> ("nothing_in_progress", `Null, "No merge or rebase is in progress")
        in
        { Tool.code; id; text }
  in
  let chosen arguments = Result.bind (Files.paths arguments) (function [] -> Error (`Git No_paths) | paths -> Ok paths) in
  let on_paths arguments command =
    Result.map_error failure
      (Result.bind (chosen arguments) (fun paths ->
           Result.map (fun _ -> `Assoc [ ("paths", strings paths) ]) (run root (command @ ("--" :: paths)))))
  in
  let named check arguments key =
    Result.bind (Tool.argument arguments key) (fun name -> if name = "" || name.[0] = '-' then Error (`Git (check name)) else Ok name)
  in
  let branch arguments key = named (fun name -> Bad_branch name) arguments key in
  let commit arguments key = named (fun name -> Bad_commit name) arguments key in
  let path arguments = Result.bind (Tool.argument arguments "path") Files.inside in
  let index arguments = Result.map_error (fun failure -> `Tool failure) (Tool.given_number arguments "index") in
  let said output = Ok (`Assoc [ ("output", `String (String.trim output)) ]) in
  let file_pair path before after =
    `Assoc [ ("path", `String path); ("language", `String (Files.language path)); ("before", `String before); ("after", `String after) ]
  in
  let commits output =
    `List
      (List.filter_map
         (fun line ->
           match String.split_on_char '\x1f' line with
           | [ hash; author; date; decorations; subject ] ->
               Some
                 (`Assoc
                    [
                      ("hash", `String hash);
                      ("author", `String author);
                      ("date", `String date);
                      ("subject", `String subject);
                      ("refs", `List (refs decorations));
                    ])
           | _ -> None)
         (lines output))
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
              match call root (common @ [ "--no-index"; "--"; "/dev/null"; path ]) with
              | Unix.WEXITED (0 | 1), text, _ -> Ok text
              | _, _, report -> Error (`Git (Failed { command = common @ [ "--no-index"; path ]; report })))
          | Error _ -> Ok "")
    in
    Result.bind read Patch.parse
  in
  let on_hunk arguments side apply =
    Result.map_error failure
      (Result.bind (path arguments) (fun path ->
           Result.bind (index arguments) (fun index ->
               Result.bind (changes side ~context:3 path) (fun patch ->
                   Result.bind (Option.to_result ~none:(`Git (No_hunk { path; index })) (Patch.only patch index)) (fun ((hunk : Hunk.t), text) ->
                       let expected = Option.value ~default:hunk.header (Tool.text arguments "header") in
                       if expected <> hunk.header then Error (`Git (Stale_hunk { path; index; header = hunk.header }))
                       else
                         Result.map
                           (fun () -> `Assoc [ ("path", `String path); ("index", `Int index); ("header", `String hunk.header) ])
                           (apply path text))))))
  in
  let applied path text arguments =
    Result.map_error
      (function `Git (Failed { report; _ }) -> `Git (Patch_rejected { path; report }) | other -> other)
      (Result.map ignore (run ~input:text root ([ "apply"; "--whitespace=nowarn" ] @ arguments @ [ "-" ])))
  in
  let current () =
    Result.map_error (fun _ -> `Git Detached_head) (Result.map String.trim (run root [ "symbolic-ref"; "-q"; "--short"; "HEAD" ]))
  in
  let remotes () =
    Result.bind (run root [ "remote" ]) (fun output ->
        match lines output with [] -> Error (`Git No_remote) | first :: _ as names -> Ok (first, names))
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
  let head () = Result.map (fun output -> `String (String.trim output)) (run root [ "rev-parse"; "--short"; "HEAD" ]) in
  let staged_anything () =
    match call root [ "diff"; "--cached"; "--quiet" ] with
    | Unix.WEXITED 1, _, _ -> `Staged
    | _ -> ( match underway root with Some Merging -> `Staged | Some Rebasing | None -> `Clean)
  in
  let texts before after =
    let shape text = if String.length text > 524_288 then `Large else if String.contains text '\000' then `Binary else `Text in
    match (shape before, shape after) with
    | `Large, _ | _, `Large -> `Assoc [ ("tag", `String "large") ]
    | `Binary, _ | _, `Binary -> `Assoc [ ("tag", `String "binary") ]
    | `Text, `Text -> `Assoc [ ("tag", `String "shown"); ("before", `String before); ("after", `String after) ]
  in
  let shown revision path = Result.value ~default:"" (run root [ "show"; revision ^ ":" ^ path ]) in
  let current_or_head () = Result.value ~default:"HEAD" (Result.map String.trim (run root [ "symbolic-ref"; "-q"; "--short"; "HEAD" ])) in
  let paths_field = Tool.required "paths" `String "Paths from the project root: a JSON array of strings or one path per line" in
  let path_field = Tool.required "path" `String "Path from the project root" in
  let index_field = Tool.required "index" `Integer "The hunk's index in git_hunks, from 0" in
  let header_field = Tool.optional "header" `String "The hunk's header as git_hunks gave it; refused as stale when it changed" in
  [
    {
      Tool.name = "git_status";
      about = "The current branch, its upstream with commits ahead and behind, and the changed files of the working tree.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun output ->
                 let headed line =
                   let header = String.sub line 3 (String.length line - 3) in
                   let tracking name rest =
                     let counted word =
                       List.find_map
                         (fun part ->
                           match String.split_on_char ' ' (String.trim part) with
                           | [ found; count ] when found = word -> int_of_string_opt count
                           | _ -> None)
                         (String.split_on_char ',' (String.map (function '[' | ']' -> ' ' | other -> other) rest))
                     in
                     `Assoc
                       [
                         ("name", `String name);
                         ("state", `String (Option.fold ~none:"tracking" ~some:(fun _ -> "gone") (position rest "[gone]")));
                         ("ahead", `Int (Option.value ~default:0 (counted "ahead")));
                         ("behind", `Int (Option.value ~default:0 (counted "behind")));
                       ]
                   in
                   match header with
                   | unborn when String.starts_with ~prefix:"No commits yet on " unborn ->
                       [ ("branch", `String (String.sub unborn 18 (String.length unborn - 18))); ("head", `String "unborn"); ("upstream", `Null) ]
                   | "HEAD (no branch)" -> [ ("branch", `String "HEAD"); ("head", `String "detached"); ("upstream", `Null) ]
                   | attached ->
                       Option.fold
                         ~none:[ ("branch", `String attached); ("head", `String "attached"); ("upstream", `Null) ]
                         ~some:(fun dots ->
                           let rest = String.sub attached (dots + 3) (String.length attached - dots - 3) in
                           let name, counts =
                             Option.fold ~none:(rest, "")
                               ~some:(fun space -> (String.sub rest 0 space, String.sub rest space (String.length rest - space)))
                               (String.index_opt rest ' ')
                           in
                           [ ("branch", `String (String.sub attached 0 dots)); ("head", `String "attached"); ("upstream", tracking name counts) ])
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
                         let entry status staged = `Assoc [ ("path", `String path); ("status", `String status); ("staged", `String staged) ] in
                         let named = function 'A' -> "added" | 'D' -> "deleted" | 'R' -> "renamed" | _ -> "modified" in
                         let entries =
                           match (line.[0], line.[1]) with
                           | '?', _ -> [ entry "untracked" "no" ]
                           | ('U', _ | _, 'U' | 'A', 'A' | 'D', 'D') -> [ entry "conflicted" "no" ]
                           | index, worktree ->
                               List.filter_map
                                 (fun (code, staged) -> if code = ' ' then None else Some (entry (named code) staged))
                                 [ (index, "yes"); (worktree, "no") ]
                         in
                         (head, List.rev_append entries files))
                     ([ ("branch", `String ""); ("head", `String "attached"); ("upstream", `Null) ], [])
                     (lines output)
                 in
                 `Assoc (head @ [ ("files", `List (List.rev files)) ]))
               (run root [ "status"; "--porcelain=v1"; "-b"; "-uall" ])));
    };
    {
      name = "git_log";
      about = "The latest commits of the current branch.";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "How many commits, 20 by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun output -> `Assoc [ ("commits", commits output) ])
               (run root [ "log"; "-n"; string_of_int (Tool.number arguments "limit" ~default:20); "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s" ])));
    };
    {
      name = "git_diff";
      about = "A file as in the last commit and as in the working tree.";
      access = Tool.Reads;
      fields = [ path_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun path ->
                 let before = Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ]) in
                 let after =
                   match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with
                   | exception Sys_error _ -> ""
                   | text -> text
                 in
                 file_pair path before after)
               (path arguments)));
    };
    {
      name = "git_branches";
      about = "The local branches, the current one, and the remote branches.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.bind (run root [ "branch"; "--list" ]) (fun output ->
                 Result.map
                   (fun remote ->
                     let branches = lines output in
                     let current = List.find_opt (String.starts_with ~prefix:"* ") branches in
                     `Assoc
                       [
                         ("current", `String (Option.fold ~none:"" ~some:(fun b -> String.sub b 2 (String.length b - 2)) current));
                         ("branches", `List (List.map (fun b -> `String (String.trim (String.sub b 2 (String.length b - 2)))) branches));
                         ("remotes", strings (List.filter (fun name -> position name "/HEAD" = None) (List.map String.trim (lines remote))));
                       ])
                   (run root [ "branch"; "--remotes"; "--format=%(refname:short)" ]))));
    };
    {
      name = "git_diff_staged";
      about = "A file as in the last commit and as in the index (what the commit will hold).";
      access = Tool.Reads;
      fields = [ path_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun path ->
                 file_pair path (Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ])) (Result.value ~default:"" (run root [ "show"; ":" ^ path ])))
               (path arguments)));
    };
    {
      name = "git_hunks";
      about =
        "The hunks of a file's unstaged changes (index to working tree), or of its staged ones (last commit to index). Each line's kind is context, added or removed.";
      access = Tool.Reads;
      fields = [ path_field; Tool.optional "staged" `Boolean "true for the staged changes; the unstaged ones by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (path arguments) (fun path ->
                 let side = Tool.flag arguments "staged" ~set:`Staged ~unset:`Unstaged in
                 Result.map
                   (fun (patch : Patch.t) ->
                     `Assoc
                       [
                         ("path", `String path);
                         ("staged", `Bool (side = `Staged));
                         ("hunks", `List (List.mapi Hunk.to_json patch.hunks));
                       ])
                   (changes side ~context:3 path))));
    };
    {
      name = "git_changes";
      about =
        "The working tree's changes file by file, each side apart: the staged one (last commit to index) and the unstaged one \
         (index to working tree), with its hunks as git_hunks numbers them and the file's text on both ends of the side. Files past \
         the limit come with their status only.";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "How many files carry their hunks and texts, 40 by default" ];
      run =
        (fun arguments ->
          let limit = Tool.number arguments "limit" ~default:40 in
          let built path =
            let rec within kept = function
              | [] | [ _ ] -> None
              | ("_build" | "node_modules") as folder :: _ -> Some (String.concat "/" (List.rev (folder :: kept)) ^ "/")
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
                 let worktree path = match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with exception Sys_error _ -> "" | text -> text in
                 let side kind ~detailed path before after =
                   match detailed with
                   | `Omitted -> `Assoc [ ("hunks", `List []); ("texts", `Assoc [ ("tag", `String "omitted") ]) ]
                   | `Detailed ->
                       let hunks = Result.fold ~ok:(fun (patch : Patch.t) -> List.mapi Hunk.to_json patch.hunks) ~error:(fun _ -> []) (changes kind ~context:3 path) in
                       `Assoc [ ("hunks", `List hunks); ("texts", texts (before ()) (after ())) ]
                 in
                 let status index tree =
                   match (index, tree) with
                   | '?', _ -> "untracked"
                   | ('U', _ | _, 'U' | 'A', 'A' | 'D', 'D') -> "conflicted"
                   | ('A', _ | _, 'A') -> "added"
                   | ('D', _ | _, 'D') -> "deleted"
                   | ('R', _ | _, 'R') -> "renamed"
                   | _ -> "modified"
                 in
                 let files =
                   List.mapi
                     (fun at (index, tree, path) ->
                       let detailed = if at < limit then `Detailed else `Omitted in
                       let named = status index tree in
                       let staged =
                         match (named, index) with
                         | ("untracked" | "conflicted"), _ | _, ' ' -> `Null
                         | _ -> side `Staged ~detailed path (fun () -> shown "HEAD" path) (fun () -> shown "" path)
                       in
                       let unstaged =
                         match (named, tree) with
                         | "conflicted", _ -> `Null
                         | "untracked", _ -> side `Unstaged ~detailed path (fun () -> "") (fun () -> worktree path)
                         | _, ' ' -> `Null
                         | _ -> side `Unstaged ~detailed path (fun () -> shown "" path) (fun () -> worktree path)
                       in
                       `Assoc [ ("path", `String path); ("status", `String named); ("staged", staged); ("unstaged", unstaged) ])
                     (List.sort (fun (_, _, a) (_, _, b) -> compare a b) (records (String.split_on_char '\000' output)))
                 in
                 `Assoc
                   [
                     ("branch", `String (current_or_head ()));
                     ("files", `List files);
                     ("left_out", `List (List.map (fun folder -> `String folder) left_out));
                   ])
               (run root ([ "status"; "--porcelain=v1"; "-z"; "-uall"; "--"; "." ] @ List.map (fun (untracked, _) -> ":(exclude)" ^ untracked) collapsed))));
    };
    {
      name = "git_incoming";
      about =
        "Local branches with commits the current branch lacks, only those named or under a prefix when asked: how many commits, the \
         commit they forked from it at, and the files they change since then.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "prefix" `String "Only branches whose name starts with it, such as teaide/";
          Tool.optional "branches" `Strings "Only these branches, by name";
        ];
      run =
        (fun arguments ->
          let prefix = Option.value ~default:"" (Tool.text arguments "prefix") in
          let named =
            match Yojson.Safe.Util.member "branches" arguments with
            | `List names -> Some (List.filter_map (function `String name -> Some name | _ -> None) names)
            | _ -> None
          in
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
                        Option.map (fun ahead -> (name, ahead))
                          (Option.bind (Result.to_option (run root [ "rev-list"; "--count"; "HEAD.." ^ name ])) (fun text -> int_of_string_opt (String.trim text))))
                      (List.filter wanted (List.map String.trim (lines output))))
                  (run root [ "branch"; "--list"; "--format=%(refname:short)" ])
          in
          Result.map_error failure
            (Result.map
               (fun counts ->
                 `Assoc
                   [
                     ("branch", `String into);
                     ( "incoming",
                       `List
                         (List.filter_map
                            (fun (name, ahead) ->
                              match run root [ "merge-base"; "HEAD"; name ] with
                              | Ok base ->
                                  let base = String.trim base in
                                  Some
                                    (`Assoc
                                       [
                                         ("name", `String name);
                                         ("ahead", `Int ahead);
                                         ("base", `String base);
                                         ("files", name_status (Result.value ~default:"" (run root [ "diff"; "--name-status"; "-z"; "-M"; base; name; "--" ])));
                                       ])
                              | Error _ -> None)
                            (List.filter (fun (name, ahead) -> ahead > 0 && name <> into && wanted name) counts)) );
                   ])
               counted));
    };
    {
      name = "git_preview";
      about =
        "What merging a branch into the current one brings: the commit they forked at, the files the branch changes since then, \
         and each file as there and as on the branch.";
      access = Tool.Reads;
      fields = [ Tool.required "branch" `String "The branch to bring in" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "branch") (fun name ->
                 Result.bind (run root [ "merge-base"; "HEAD"; name ]) (fun base ->
                     let base = String.trim base in
                     Result.map
                       (fun output ->
                         let ahead = Option.value ~default:0 (int_of_string_opt (String.trim (Result.value ~default:"0" (run root [ "rev-list"; "--count"; "HEAD.." ^ name ])))) in
                         let files =
                           List.map
                             (fun entry ->
                               let path = Yojson.Safe.Util.(to_string (member "path" entry)) in
                               `Assoc [ ("path", `String path); ("status", Yojson.Safe.Util.member "status" entry); ("texts", texts (shown base path) (shown name path)) ])
                             (Yojson.Safe.Util.to_list (name_status output))
                         in
                         `Assoc [ ("branch", `String name); ("into", `String (current_or_head ())); ("base", `String base); ("ahead", `Int ahead); ("files", `List files) ])
                       (run root [ "diff"; "--name-status"; "-z"; "-M"; base; name; "--" ])))));
    };
    {
      name = "git_stage_hunk";
      about = "Stage one hunk of a file's unstaged changes (git apply --cached).";
      access = Tool.Changes;
      fields = [ path_field; index_field; header_field ];
      run = (fun arguments -> on_hunk arguments `Unstaged (fun path text -> applied path text [ "--cached" ]));
    };
    {
      name = "git_unstage_hunk";
      about = "Take one hunk of a file's staged changes out of the index (git apply --cached --reverse).";
      access = Tool.Changes;
      fields = [ path_field; index_field; header_field ];
      run = (fun arguments -> on_hunk arguments `Staged (fun path text -> applied path text [ "--cached"; "--reverse" ]));
    };
    {
      name = "git_discard_hunk";
      about = "Drop one hunk of a file's unstaged changes from the working tree; the file goes to the trash in .teaide/trash first.";
      access = Tool.Changes;
      fields = [ path_field; index_field; header_field ];
      run =
        (fun arguments ->
          on_hunk arguments `Unstaged (fun path text ->
              let full = Filename.concat root path in
              match (In_channel.with_open_bin full In_channel.input_all, (Unix.stat full).st_perm) with
              | exception Sys_error report -> Error (`Files (Files.Unreadable { path; report }))
              | exception Unix.Unix_error (error, _, _) -> Error (`Files (Files.Unreadable { path; report = Unix.error_message error }))
              | kept, permissions ->
                  Result.bind (Files.trash root path) (fun _ ->
                      match Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] permissions full (fun channel -> Out_channel.output_string channel kept) with
                      | exception Sys_error report -> Error (`Files (Files.Unwritable { path; report }))
                      | () -> applied path text [ "--reverse" ])));
    };
    {
      name = "git_line_changes";
      about = "Gutter marks for an editor: the lines of a file added, modified or deleted against the index.";
      access = Tool.Reads;
      fields = [ path_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (path arguments) (fun path ->
                 Result.map
                   (fun (patch : Patch.t) ->
                     let mark kind first last (hunk : Hunk.t) =
                       `Assoc [ ("kind", `String kind); ("start", `Int first); ("end", `Int last); ("removed", `Int hunk.before.count) ]
                     in
                     `Assoc
                       [
                         ("path", `String path);
                         ( "changes",
                           `List
                             (List.map
                                (fun (hunk : Hunk.t) ->
                                  match (hunk.before.count, hunk.after.count) with
                                  | 0, added -> mark "added" hunk.after.start (hunk.after.start + added - 1) hunk
                                  | _, 0 -> mark "deleted" hunk.after.start hunk.after.start hunk
                                  | _, changed -> mark "modified" hunk.after.start (hunk.after.start + changed - 1) hunk)
                                patch.hunks) );
                       ])
                   (changes `Unstaged ~context:0 path))));
    };
    {
      name = "git_stage";
      about = "Add files to the index (git add).";
      access = Tool.Changes;
      fields = [ paths_field ];
      run = (fun arguments -> on_paths arguments [ "add"; "--all" ]);
    };
    {
      name = "git_unstage";
      about = "Take files out of the index without touching the working tree.";
      access = Tool.Changes;
      fields = [ paths_field ];
      run = (fun arguments -> on_paths arguments [ "restore"; "--staged" ]);
    };
    {
      name = "git_discard";
      about = "Drop the working tree's changes; the current files go to the trash in .teaide/trash first.";
      access = Tool.Changes;
      fields = [ paths_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (chosen arguments) (fun paths ->
                 Result.map
                   (fun trashed ->
                     `Assoc
                       [
                         ("paths", strings paths);
                         ("trash", `List (List.map (fun (path, target) -> `Assoc [ ("path", `String path); ("trash", `String target) ]) trashed));
                       ])
                   (List.fold_right
                      (fun path rest ->
                        Result.bind rest (fun rest ->
                            let kept =
                              match Unix.lstat (Filename.concat root path) with
                              | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Ok rest
                              | _ -> Result.map (fun target -> (path, target) :: rest) (Files.trash root path)
                            in
                            Result.bind kept (fun kept ->
                                match run root [ "ls-files"; "--error-unmatch"; "--"; path ] with
                                | Error _ -> Ok kept
                                | Ok _ -> Result.map (fun _ -> kept) (run root [ "restore"; "--"; path ]))))
                      paths (Ok [])))));
    };
    {
      name = "git_commit";
      about = "Commit the index with a message; amend rewrites the last commit (an empty message keeps its message), signoff adds a Signed-off-by line.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "message" `String "The commit message";
          Tool.optional "amend" `Boolean "true to rewrite the last commit instead of adding one";
          Tool.optional "signoff" `Boolean "true to add a Signed-off-by line";
        ];
      run =
        (fun arguments ->
          let message = String.trim (Option.value ~default:"" (Tool.text arguments "message")) in
          let signoff = Tool.flag arguments "signoff" ~set:[ "--signoff" ] ~unset:[] in
          let committed =
            match (Tool.flag arguments "amend" ~set:`Amend ~unset:`Fresh, message, staged_anything ()) with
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
                 Result.bind (run root [ "log"; "-1"; "--format=%h%x1f%s" ]) (fun output ->
                     match String.split_on_char '\x1f' (String.trim output) with
                     | [ hash; subject ] -> Ok (`Assoc [ ("hash", `String hash); ("subject", `String subject) ])
                     | _ -> Error (`Git Committed_unread)))));
    };
    {
      name = "git_checkout";
      about = "Switch to a branch.";
      access = Tool.Changes;
      fields = [ Tool.required "branch" `String "The branch name" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "branch") (fun name ->
                 Result.map (fun _ -> `Assoc [ ("branch", `String name) ]) (overwriting (run root [ "switch"; name ])))));
    };
    {
      name = "git_create_branch";
      about = "Create a branch at the current commit and switch to it.";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "The new branch name" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "name") (fun name ->
                 Result.map (fun _ -> `Assoc [ ("branch", `String name) ]) (run root [ "switch"; "-c"; name ]))));
    };
    {
      name = "git_branch_create";
      about = "Create a branch without switching to it, at a commit or at the current one.";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "The new branch name"; Tool.optional "from" `String "Where it starts: a commit, branch or tag; HEAD by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "name") (fun name ->
                 Result.bind
                   (Option.fold ~none:(Ok "HEAD") ~some:(fun _ -> commit arguments "from") (Tool.text arguments "from"))
                   (fun start ->
                     match run root [ "rev-parse"; "-q"; "--verify"; "refs/heads/" ^ name ] with
                     | Ok _ -> Error (`Git (Branch_exists name))
                     | Error _ -> Result.map (fun _ -> `Assoc [ ("branch", `String name); ("from", `String start) ]) (run root [ "branch"; name; start ])))));
    };
    {
      name = "git_branch_delete";
      about = "Delete a local branch; force deletes it even when its commits are merged nowhere.";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "The branch name"; Tool.optional "force" `Boolean "true to delete an unmerged branch" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "name") (fun name ->
                 Result.map
                   (fun _ -> `Assoc [ ("branch", `String name) ])
                   (classified
                      [ ("not fully merged", fun _ -> Not_merged name); ("checked out", fun _ -> Checked_out name); ("used by worktree", fun _ -> Checked_out name) ]
                      (run root [ "branch"; Tool.flag arguments "force" ~set:"-D" ~unset:"-d"; name ])))));
    };
    {
      name = "git_branch_rename";
      about = "Rename a branch, the current one by default.";
      access = Tool.Changes;
      fields = [ Tool.optional "name" `String "The branch to rename; the current one by default"; Tool.required "to" `String "The new name" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (branch arguments "to") (fun target ->
                 Result.bind
                   (Option.fold ~none:(current ()) ~some:(fun _ -> branch arguments "name") (Tool.text arguments "name"))
                   (fun name ->
                     Result.map
                       (fun _ -> `Assoc [ ("from", `String name); ("branch", `String target) ])
                       (classified [ ("already exists", fun _ -> Branch_exists target) ] (run root [ "branch"; "-m"; name; target ]))))));
    };
    {
      name = "git_merge";
      about = "Merge a branch into the current one; conflicts stop it with merge_conflict until they are resolved.";
      access = Tool.Changes;
      fields = [ Tool.required "branch" `String "The branch or commit to merge" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (commit arguments "branch") (fun name ->
                 Result.bind (settled root Merging (overwriting (run root [ "merge"; "--no-edit"; name ]))) (fun output ->
                     Result.map (fun hash -> `Assoc [ ("output", `String (String.trim output)); ("head", hash) ]) (head ())))));
    };
    {
      name = "git_rebase";
      about = "Replay the current branch's commits onto another; conflicts stop it with merge_conflict until they are resolved.";
      access = Tool.Changes;
      fields = [ Tool.required "onto" `String "The branch or commit to rebase onto" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (commit arguments "onto") (fun onto ->
                 Result.bind (settled root Rebasing (overwriting (run root [ "rebase"; onto ]))) (fun output ->
                     Result.map (fun hash -> `Assoc [ ("output", `String (String.trim output)); ("head", hash) ]) (head ())))));
    };
    {
      name = "git_conflicts";
      about = "The merge or rebase in progress and its conflicted files, with how many conflict regions each holds.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun paths ->
                 let regions path =
                   match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with
                   | exception Sys_error _ -> 0
                   | text -> List.length (List.filter (String.starts_with ~prefix:"<<<<<<<") (String.split_on_char '\n' text))
                 in
                 `Assoc
                   [
                     ("operation", `String (match underway root with Some Merging -> "merge" | Some Rebasing -> "rebase" | None -> "none"));
                     ( "files",
                       `List
                         (List.map
                            (fun path -> `Assoc [ ("path", `String path); ("language", `String (Files.language path)); ("regions", `Int (regions path)) ])
                            paths) );
                   ])
               (conflicted root)));
    };
    {
      name = "git_resolve";
      about =
        "Resolve a conflicted file: take ours, theirs, or both sides of every region, or mark it resolved after editing it by hand; then stage it.";
      access = Tool.Changes;
      fields = [ path_field; Tool.required "choice" (`Choice [ "ours"; "theirs"; "both"; "resolved" ]) "ours, theirs, both or resolved" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (path arguments) (fun path ->
                 Result.bind
                   (Result.bind (Tool.argument arguments "choice") (function
                     | "ours" -> Ok (`Ours, "ours")
                     | "theirs" -> Ok (`Theirs, "theirs")
                     | "both" -> Ok (`Both, "both")
                     | "resolved" -> Ok (`Resolved, "resolved")
                     | other -> Error (`Tool { Tool.code = "bad_choice"; id = `String other; text = "Choose ours, theirs, both or resolved, not " ^ other })))
                   (fun (choice, chosen) ->
                     Result.bind (conflicted root) (fun paths ->
                         let full = Filename.concat root path in
                         let read () =
                           match In_channel.with_open_bin full In_channel.input_all with
                           | exception Sys_error report -> Error (`Files (Files.Unreadable { path; report }))
                           | text -> Ok text
                         in
                         let resolved =
                           match (List.find_opt (String.equal path) paths, choice) with
                           | None, _ -> Error (`Git (Not_conflicted path))
                           | Some _, `Ours -> Result.map ignore (run root [ "checkout"; "--ours"; "--"; path ])
                           | Some _, `Theirs -> Result.map ignore (run root [ "checkout"; "--theirs"; "--"; path ])
                           | Some _, `Both ->
                               Result.bind (read ()) (fun text ->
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
                           | Some _, `Resolved ->
                               Result.bind (read ()) (fun text ->
                                   match List.find_opt (String.starts_with ~prefix:"<<<<<<<") (String.split_on_char '\n' text) with
                                   | Some _ -> Error (`Git (Markers_left path))
                                   | None -> Ok ())
                         in
                         Result.bind resolved (fun () ->
                             Result.map (fun _ -> `Assoc [ ("path", `String path); ("choice", `String chosen) ]) (run root [ "add"; "--"; path ])))))));
    };
    {
      name = "git_continue";
      about = "Go on with the merge or rebase in progress once its conflicts are resolved.";
      access = Tool.Changes;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (match underway root with
            | None -> Error (`Git Nothing_in_progress)
            | Some operation ->
                Result.bind (conflicted root) (function
                  | _ :: _ as paths -> Error (`Git (Merge_conflict { operation; paths }))
                  | [] ->
                      Result.bind
                        (settled root operation
                           (match operation with Merging -> run root [ "commit"; "--no-edit"; "--cleanup=strip" ] | Rebasing -> run root [ "rebase"; "--continue" ]))
                        (fun output -> Result.map (fun hash -> `Assoc [ ("output", `String (String.trim output)); ("head", hash) ]) (head ())))));
    };
    {
      name = "git_abort";
      about = "Give up the merge or rebase in progress and go back to where it started.";
      access = Tool.Changes;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (match underway root with
            | None -> Error (`Git Nothing_in_progress)
            | Some Merging -> Result.bind (run root [ "merge"; "--abort" ]) said
            | Some Rebasing -> Result.bind (run root [ "rebase"; "--abort" ]) said));
    };
    {
      name = "git_fetch";
      about = "Download the remotes' new commits and branches (git fetch --all --prune).";
      access = Tool.Changes;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.bind (remotes ()) (fun (_, names) ->
                 Result.map
                   (fun output -> `Assoc [ ("remotes", strings names); ("output", `String (String.trim output)) ])
                   (networked [ "fetch"; "--all"; "--prune" ]))));
    };
    {
      name = "git_pull";
      about = "Fetch the upstream and merge it into the current branch; conflicts stop it with merge_conflict.";
      access = Tool.Changes;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.bind (remotes ()) (fun _ ->
                 Result.bind (current ()) (fun name ->
                     Result.bind (upstream name) (fun _ ->
                         Result.bind (settled root Merging (networked [ "pull"; "--no-rebase"; "--no-edit" ])) said)))));
    };
    {
      name = "git_push";
      about = "Push the current branch to its upstream; a branch without one is published to origin (or the only remote) and tracks it.";
      access = Tool.Changes;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.bind (remotes ()) (fun (first, names) ->
                 Result.bind (current ()) (fun name ->
                     let target =
                       match upstream name with
                       | Ok _ -> [ "push" ]
                       | Error _ -> [ "push"; "--set-upstream"; (if List.mem "origin" names then "origin" else first); name ]
                     in
                     Result.bind (networked target) (fun output ->
                         Ok (`Assoc [ ("branch", `String name); ("output", `String (String.trim output)) ]))))));
    };
    {
      name = "git_remotes";
      about = "The remotes with the URL each fetches from.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun output ->
                 `Assoc
                   [
                     ( "remotes",
                       `List
                         (List.filter_map
                            (fun line ->
                              match String.split_on_char '\t' line with
                              | [ name; rest ] when String.ends_with ~suffix:"(fetch)" rest ->
                                  Some (`Assoc [ ("name", `String name); ("url", `String (String.trim (String.sub rest 0 (String.length rest - 7)))) ])
                              | _ -> None)
                            (lines output)) );
                   ])
               (run root [ "remote"; "-v" ])));
    };
    {
      name = "git_checkout_pull_request";
      about = "Fetch a pull request's head (refs/pull/N/head) from a remote into a local branch and switch to it, as gh pr checkout does.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "number" `Integer "The pull request number";
          Tool.required "branch" `String "The pull request's head branch; the local branch is pr/<number>/<branch>, so it never resets one of yours";
          Tool.optional "remote" `String "The remote to fetch from; origin, else the only remote";
        ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Result.map_error (fun failure -> `Tool failure) (Tool.given_number arguments "number")) (fun number ->
                 Result.bind (branch arguments "branch") (fun name ->
                     Result.bind (remotes ()) (fun (first, names) ->
                         let remote = Option.value ~default:(if List.mem "origin" names then "origin" else first) (Tool.text arguments "remote") in
                         let tracking = Printf.sprintf "refs/remotes/%s/pull/%d" remote number in
                         let name = Printf.sprintf "pr/%d/%s" number name in
                         Result.bind (if List.mem remote names then Ok () else Error (`Git (Unknown_remote remote))) (fun () ->
                         Result.bind (networked [ "fetch"; "--"; remote; Printf.sprintf "+refs/pull/%d/head:%s" number tracking ]) (fun _ ->
                             Result.bind (overwriting (run root [ "switch"; "-C"; name; tracking ])) (fun _ ->
                                 Result.map
                                   (fun commit -> `Assoc [ ("branch", `String name); ("number", `Int number); ("remote", `String remote); ("head", commit) ])
                                   (head ())))))))));
    };
    {
      name = "git_tags";
      about = "The tags, newest first, with the commit each points at.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun output ->
                 `Assoc
                   [
                     ( "tags",
                       `List
                         (List.filter_map
                            (fun line ->
                              match String.split_on_char '\x1f' line with
                              | [ name; hash; date; subject ] ->
                                  Some (`Assoc [ ("name", `String name); ("hash", `String hash); ("date", `String date); ("subject", `String subject) ])
                              | _ -> None)
                            (lines output)) );
                   ])
               (run root
                  [
                    "for-each-ref";
                    "--sort=-creatordate";
                    "--format=%(refname:short)%1f%(if)%(*objectname)%(then)%(*objectname:short)%(else)%(objectname:short)%(end)%1f%(creatordate:relative)%1f%(subject)";
                    "refs/tags";
                  ])));
    };
    {
      name = "git_tag_create";
      about = "Tag a commit, the current one by default; a message makes an annotated tag.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "name" `String "The tag name";
          Tool.optional "hash" `String "The commit to tag; HEAD by default";
          Tool.optional "message" `String "A message, for an annotated tag";
        ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (named (fun name -> Bad_tag name) arguments "name") (fun name ->
                 Result.bind
                   (Option.fold ~none:(Ok "HEAD") ~some:(fun _ -> commit arguments "hash") (Tool.text arguments "hash"))
                   (fun target ->
                     match run root [ "rev-parse"; "-q"; "--verify"; "refs/tags/" ^ name ] with
                     | Ok _ -> Error (`Git (Tag_exists name))
                     | Error _ ->
                         let annotated =
                           Option.fold ~none:[] ~some:(fun message -> [ "-a"; "--cleanup=verbatim"; "-m"; message ])
                             (Option.bind (Tool.text arguments "message") (fun message -> if String.trim message = "" then None else Some message))
                         in
                         Result.bind (run root ([ "tag" ] @ annotated @ [ name; target ])) (fun _ ->
                             Result.map
                               (fun hash -> `Assoc [ ("tag", `String name); ("hash", `String (String.trim hash)) ])
                               (run root [ "rev-parse"; "--short"; target ^ "^{commit}" ]))))));
    };
    {
      name = "git_graph";
      about = "The commit graph of every branch and tag, newest first, each commit with its parents and the lane it is drawn in.";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "How many commits, 100 by default" ];
      run =
        (fun arguments ->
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
                       let continued =
                         List.mapi (fun at slot -> if at = lane then List.nth_opt parents 0 else if slot = Some hash then None else slot) widened
                       in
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
                 `Assoc
                   [
                     ( "commits",
                       `List
                         (List.map2
                            (fun (hash, parents, author, date, decorations, subject) lane ->
                              `Assoc
                                [
                                  ("hash", `String hash);
                                  ("parents", strings parents);
                                  ("refs", `List (refs decorations));
                                  ("author", `String author);
                                  ("date", `String date);
                                  ("subject", `String subject);
                                  ("lane", `Int lane);
                                ])
                            rows (List.rev placed)) );
                   ])
               (run root
                  [
                    "log";
                    "--topo-order";
                    "--branches";
                    "--tags";
                    "--remotes";
                    "HEAD";
                    "-n";
                    string_of_int (Tool.number arguments "limit" ~default:100);
                    "--format=%h%x1f%p%x1f%an%x1f%ar%x1f%D%x1f%s";
                  ])));
    };
    {
      name = "git_hotspots";
      about =
        "Files that change often and are large, where bugs and conflicts gather: the commits that touched each file (churn), its \
         lines now, and score = commits × lines, highest first.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "since" `String "How far back, as git understands it (e.g. 1.year, 6.months); all history by default";
          Tool.optional "limit" `Integer "How many files, 25 by default";
        ];
      run =
        (fun arguments ->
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
                 `Assoc
                   [
                     ( "files",
                       `List
                         (List.filteri
                            (fun index _ -> index < Tool.number arguments "limit" ~default:25)
                            (List.map
                               (fun (path, commits, size) ->
                                 `Assoc [ ("path", `String path); ("commits", `Int commits); ("lines", `Int size); ("score", `Int (commits * size)) ])
                               (List.sort (fun (p1, c1, s1) (p2, c2, s2) -> compare (c2 * s2, p1) (c1 * s1, p2)) scored))) );
                   ])
               (run root
                  ([ "log"; "--format="; "--name-only"; "--no-renames" ]
                  @ Option.fold ~none:[] ~some:(fun since -> [ "--since=" ^ since ]) (Tool.text arguments "since")))));
    };
    {
      name = "git_churn";
      about =
        "Where work happens, month by month: the files changed in the most commits over the period, each with its commits per \
         month (counts line up with months, oldest first, every month of the period included) and its total.";
      access = Tool.Reads;
      fields =
        [
          Tool.optional "since" `String "How far back, as git understands it (e.g. 6.months, 2.years); 1.year by default";
          Tool.optional "limit" `Integer "How many files, 12 by default";
        ];
      run =
        (fun arguments ->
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
                 `Assoc
                   [
                     ("months", strings months);
                     ( "files",
                       `List
                         (List.filteri
                            (fun index _ -> index < Tool.number arguments "limit" ~default:12)
                            (List.map
                               (fun (path, total) ->
                                 `Assoc
                                   [
                                     ("path", `String path);
                                     ("total", `Int total);
                                     ("counts", `List (List.map (fun month -> `Int (Option.value ~default:0 (Hashtbl.find_opt counts (path, month)))) months));
                                   ])
                               ranked)) );
                   ])
               (run root
                  [ "log"; "--format=%x1e%cs"; "--name-only"; "--no-renames"; "--since=" ^ Option.value ~default:"1.year" (Tool.text arguments "since") ])));
    };
    {
      name = "git_file_history";
      about = "The commits that changed a file, newest first, following renames.";
      access = Tool.Reads;
      fields = [ path_field; Tool.optional "limit" `Integer "How many commits, 50 by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (path arguments) (fun path ->
                 Result.map
                   (fun output -> `Assoc [ ("path", `String path); ("commits", commits output) ])
                   (run root
                      [
                        "log";
                        "--follow";
                        "-n";
                        string_of_int (Tool.number arguments "limit" ~default:50);
                        "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s";
                        "--";
                        path;
                      ]))));
    };
    {
      name = "git_compare";
      about = "Two commits compared: the files that differ, or with a path that file as in each.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "from" `String "The older commit, branch or tag";
          Tool.required "to" `String "The newer commit, branch or tag";
          Tool.optional "path" `String "One file to compare";
        ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (commit arguments "from") (fun from ->
                 Result.bind (commit arguments "to") (fun target ->
                     match Tool.text arguments "path" with
                     | Some _ ->
                         Result.map
                           (fun path ->
                             file_pair path
                               (Result.value ~default:"" (run root [ "show"; from ^ ":" ^ path ]))
                               (Result.value ~default:"" (run root [ "show"; target ^ ":" ^ path ])))
                           (path arguments)
                     | None ->
                         Result.map
                           (fun output -> `Assoc [ ("from", `String from); ("to", `String target); ("files", name_status output) ])
                           (run root [ "diff"; "--name-status"; "-z"; "-M"; from; target; "--" ])))));
    };
    {
      name = "git_stash";
      about = "Put uncommitted changes aside (git stash).";
      access = Tool.Changes;
      fields = [];
      run = (fun _ -> Result.map_error failure (Result.bind (run root [ "stash"; "push" ]) said));
    };
    {
      name = "git_stash_pop";
      about = "Bring back the latest changes put aside (git stash pop).";
      access = Tool.Changes;
      fields = [];
      run = (fun _ -> Result.map_error failure (Result.bind (run root [ "stash"; "pop" ]) said));
    };
    {
      name = "git_blame";
      about = "Who last changed each line of a file, and in which commit.";
      access = Tool.Reads;
      fields = [ path_field ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (path arguments) (fun path ->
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
                                 `Assoc
                                   [
                                     ("line", `Int number);
                                     ("hash", `String (String.sub hash 0 (min 7 (String.length hash))));
                                     ("author", `String (Option.value ~default:"" (Hashtbl.find_opt authors hash)));
                                     ("date", `String (Option.value ~default:"" (Hashtbl.find_opt dates hash)));
                                     ("text", `String (String.sub line 1 (String.length line - 1)));
                                   ]
                                 :: rows )
                           | _, Some space -> (
                               let key = String.sub line 0 space and value = String.sub line (space + 1) (String.length line - space - 1) in
                               let hash = Option.fold ~none:"" ~some:fst commit in
                               match (key, String.split_on_char ' ' value) with
                               | "author", _ -> Hashtbl.replace authors hash value; (commit, rows)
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
                     `Assoc [ ("lines", `List (List.rev rows)) ])
                   (run root [ "blame"; "--porcelain"; "--"; path ]))));
    };
    {
      name = "git_owners";
      about =
        "Who owns a path: the CODEOWNERS file GitHub reads (.github/, the root, then docs/), its rules in file order and the \
         lines GitHub skips, the owners of the path by the last matching rule, and the ten most active authors under the path \
         by lines added and removed (all history, no merges).";
      access = Tool.Reads;
      fields = [ Tool.optional "path" `String "A file or directory from the project root; the whole repository by default" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind
               (Option.fold ~none:(Ok "") ~some:(function "" -> Ok "" | path -> Files.inside path) (Tool.text arguments "path"))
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
                          match In_channel.with_open_bin (Filename.concat root name) In_channel.input_all with
                          | exception Sys_error _ -> ""
                          | text -> text)
                        file)
                 in
                 let directory = Filename.concat root path in
                 let asked =
                   if path <> "" && (not (String.ends_with ~suffix:"/" path)) && Sys.file_exists directory && Sys.is_directory directory
                   then path ^ "/"
                   else path
                 in
                 let rule = Codeowners.owners codeowners asked in
                 let pattern (rule : Codeowners.rule) = ("pattern", `String (Codeowners.Pattern.to_string rule.pattern)) in
                 let owners (rule : Codeowners.rule) = strings (List.map Codeowners.Owner.to_string rule.owners) in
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
                                 let known, address, commits, before, after =
                                   Option.value ~default:(name, email, 0, 0, 0) (Hashtbl.find_opt tally key)
                                 in
                                 Hashtbl.replace tally key (known, address, commits + 1, before + added, after + removed)
                             | _ -> ())
                         | [] -> ())
                       (String.split_on_char '\x1e' output);
                     let ranked =
                       List.sort
                         (fun (n1, e1, c1, a1, r1) (n2, e2, c2, a2, r2) -> compare (a2 + r2, c2, n1, e1) (a1 + r1, c1, n2, e2))
                         (List.of_seq (Hashtbl.to_seq_values tally))
                     in
                     `Assoc
                       [
                         ("file", Option.fold ~none:`Null ~some:(fun name -> `String name) file);
                         ( "rules",
                           `List
                             (List.map
                                (fun (rule : Codeowners.rule) -> `Assoc [ pattern rule; ("owners", owners rule); ("line", `Int rule.line) ])
                                (Codeowners.rules codeowners)) );
                         ( "problems",
                           `List
                             (List.map
                                (fun (problem : Codeowners.problem) ->
                                  `Assoc
                                    [
                                      ("line", `Int problem.line);
                                      ("text", `String problem.text);
                                      ("why", `String (Codeowners.explain problem.why));
                                    ])
                                (Codeowners.problems codeowners)) );
                         ("path", `String path);
                         ("owners", Option.fold ~none:(`List []) ~some:owners rule);
                         ("rule", Option.fold ~none:`Null ~some:(fun (rule : Codeowners.rule) -> `Assoc [ pattern rule; ("line", `Int rule.line) ]) rule);
                         ( "authors",
                           `List
                             (List.filteri
                                (fun index _ -> index < 10)
                                (List.map
                                   (fun (name, email, commits, added, removed) ->
                                     `Assoc
                                       [
                                         ("name", `String name);
                                         ("email", `String email);
                                         ("commits", `Int commits);
                                         ("added", `Int added);
                                         ("removed", `Int removed);
                                       ])
                                   ranked)) );
                       ])
                   (run root
                      ([ "log"; "--no-merges"; "--no-renames"; "--numstat"; "--format=%x1e%aN%x1f%aE" ]
                      @ if path = "" then [] else [ "--"; path ])))));
    };
    {
      name = "git_show";
      about = "A commit: author, date, subject, parents and the files it changed.";
      access = Tool.Reads;
      fields = [ Tool.required "hash" `String "A commit hash or reference" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (commit arguments "hash") (fun hash ->
                 Result.bind (run root [ "show"; "--no-patch"; "--format=%h%x1f%an%x1f%ar%x1f%s%x1f%p%x1f%b"; hash; "--" ]) (fun header ->
                     match String.split_on_char '\x1f' (String.trim header) with
                     | [ short; author; date; subject; parents; body ] ->
                         let parents = List.filter (fun parent -> parent <> "") (String.split_on_char ' ' parents) in
                         let against =
                           match parents with
                           | first :: _ -> [ "diff"; "--name-status"; "-z"; "-M"; first; hash; "--" ]
                           | [] -> [ "diff-tree"; "--root"; "--no-commit-id"; "-r"; "-M"; "--name-status"; "-z"; hash; "--" ]
                         in
                         Result.map
                           (fun changes ->
                             `Assoc
                               [
                                 ("hash", `String short);
                                 ("author", `String author);
                                 ("date", `String date);
                                 ("subject", `String subject);
                                 ("body", `String (String.trim body));
                                 ("parents", strings parents);
                                 ("files", name_status changes);
                               ])
                           (run root against)
                     | _ -> Error (`Git (Unparsed_commit hash))))));
    };
  ]

let answers =
  let pair = Answer.(Fields [ required "path" Text; required "language" Text; required "before" Text; required "after" Text ]) in
  let hunk =
    Answer.(
      Fields
        [
          required "index" Whole;
          required "header" Text;
          required "oldStart" Whole;
          required "oldLines" Whole;
          required "newStart" Whole;
          required "newLines" Whole;
          required "lines" (Many (Fields [ required "kind" (Choice [ "context"; "added"; "removed" ]); required "text" Text ]));
        ])
  in
  let side =
    Answer.(
      Maybe
        (Fields
           [
             required "hunks" (Many hunk);
             required "texts" (Fields [ required "tag" (Choice [ "shown"; "large"; "binary"; "omitted" ]); optional "before" Text; optional "after" Text ]);
           ]))
  in
  Answer.
    [
      ( "git_status",
        Fields
          [
            required "branch" Text;
            required "head" (Choice [ "attached"; "detached"; "unborn" ]);
            required "upstream"
              (Maybe (Fields [ required "name" Text; required "state" (Choice [ "tracking"; "gone" ]); required "ahead" Whole; required "behind" Whole ]));
            required "files"
              (Many
                 (Fields
                    [
                      required "path" Text;
                      required "status" (Choice [ "added"; "deleted"; "renamed"; "modified"; "untracked"; "conflicted" ]);
                      required "staged" (Choice [ "yes"; "no" ]);
                    ]));
          ] );
      ( "git_log",
        Fields
          [
            required "commits"
              (Many (Fields [ required "hash" Text; required "author" Text; required "date" Text; required "subject" Text; required "refs" (Many Text) ]));
          ] );
      ("git_diff", pair);
      ("git_diff_staged", pair);
      ("git_branches", Fields [ required "current" Text; required "branches" (Many Text); required "remotes" (Many Text) ]);
      ("git_hunks", Fields [ required "path" Text; required "staged" Truth; required "hunks" (Many hunk) ]);
      ( "git_changes",
        Fields
          [
            required "branch" Text;
            required "files"
              (Many
                 (Fields
                    [
                      required "path" Text;
                      required "status" (Choice [ "added"; "deleted"; "renamed"; "modified"; "untracked"; "conflicted" ]);
                      required "staged" side;
                      required "unstaged" side;
                    ]));
          ] );
    ]
