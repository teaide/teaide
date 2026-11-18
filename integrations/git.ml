(** Why a git call failed. *)
type error =
  | Failed of { command : string list; report : string }  (** git's own complaint: its stderr, or its stdout when stderr is empty. *)
  | No_paths
  | Bad_branch of string
  | Bad_commit of string
  | Empty_message
  | Committed_unread  (** The commit was made, but reading it back failed. *)
  | Unparsed_commit of string

let run root arguments =
  let output, input, errors = Unix.open_process_args_full "git" (Array.of_list ("git" :: "-C" :: root :: arguments)) (Unix.environment ()) in
  close_out input;
  let text = In_channel.input_all output in
  let report = match String.trim (In_channel.input_all errors) with "" -> String.trim text | said -> said in
  match Unix.close_process_full (output, input, errors) with
  | Unix.WEXITED 0 -> Ok text
  | _ -> Error (`Git (Failed { command = arguments; report }))

let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text)

let tools root =
  let failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Git error ->
        let code, id, text =
          match error with
          | Failed { command; report } ->
              ( "git_failed",
                `Assoc [ ("command", `List (List.map (fun word -> `String word) command)); ("report", `String report) ],
                "git " ^ String.concat " " command ^ " failed" ^ if report = "" then "" else ": " ^ report )
          | No_paths -> ("no_paths", `Null, "Missing argument paths")
          | Bad_branch name -> ("bad_branch", `String name, "Invalid branch name: " ^ name)
          | Bad_commit name -> ("bad_commit", `String name, "Invalid commit: " ^ name)
          | Empty_message -> ("empty_message", `Null, "Empty commit message")
          | Committed_unread -> ("committed_unread", `Null, "The commit was made, but reading it back failed")
          | Unparsed_commit name -> ("unparsed_commit", `String name, "Cannot read commit " ^ name)
        in
        { Tool.code; id; text }
  in
  let chosen arguments = Result.bind (Files.paths arguments) (function [] -> Error (`Git No_paths) | paths -> Ok paths) in
  let on_paths arguments command =
    Result.map_error failure
      (Result.bind (chosen arguments) (fun paths ->
           Result.map (fun _ -> `Assoc [ ("paths", `List (List.map (fun path -> `String path) paths)) ]) (run root (command @ ("--" :: paths)))))
  in
  let branch arguments key =
    Result.bind (Tool.argument arguments key) (fun name ->
        if name = "" || name.[0] = '-' then Error (`Git (Bad_branch name)) else Ok name)
  in
  let said output = Ok (`Assoc [ ("output", `String (String.trim output)) ]) in
  let file_pair path before after =
    `Assoc [ ("path", `String path); ("language", `String (Files.language path)); ("before", `String before); ("after", `String after) ]
  in
  let paths_field = Tool.required "paths" `String "Paths from the project root: a JSON array of strings or one path per line" in
  [
    {
      Tool.name = "git_status";
      about = "The current branch and the changed files of the working tree.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun output ->
                 let branch, files =
                   List.fold_left
                     (fun (branch, files) line ->
                       if String.starts_with ~prefix:"## " line then
                         (List.hd (String.split_on_char '.' (String.sub line 3 (String.length line - 3))), files)
                       else
                         let path =
                           let raw = String.sub line 3 (String.length line - 3) in
                           let rec arrow i = if i + 4 > String.length raw then None else if String.sub raw i 4 = " -> " then Some i else arrow (i + 1) in
                           Option.fold ~none:raw ~some:(fun i -> String.sub raw (i + 4) (String.length raw - i - 4)) (arrow 0)
                         in
                         let entry status staged = `Assoc [ ("path", `String path); ("status", `String status); ("staged", `String staged) ] in
                         let named = function 'A' -> "added" | 'D' -> "deleted" | 'R' -> "renamed" | _ -> "modified" in
                         let entries =
                           match (line.[0], line.[1]) with
                           | '?', _ -> [ entry "untracked" "no" ]
                           | index, worktree ->
                               List.filter_map
                                 (fun (code, staged) -> if code = ' ' then None else Some (entry (named code) staged))
                                 [ (index, "yes"); (worktree, "no") ]
                         in
                         (branch, List.rev_append entries files))
                     ("", []) (lines output)
                 in
                 `Assoc [ ("branch", `String branch); ("files", `List (List.rev files)) ])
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
               (fun output ->
                 `Assoc
                   [
                     ( "commits",
                       `List
                         (List.filter_map
                            (fun line ->
                              match String.split_on_char '\x1f' line with
                              | [ hash; author; date; refs; subject ] ->
                                  Some
                                    (`Assoc
                                       [
                                         ("hash", `String hash);
                                         ("author", `String author);
                                         ("date", `String date);
                                         ("subject", `String subject);
                                         ( "refs",
                                           `List
                                             (List.concat_map
                                                (fun name ->
                                                  match String.trim name with
                                                  | "" -> []
                                                  | name when String.starts_with ~prefix:"HEAD -> " name ->
                                                      [ `String "HEAD"; `String (String.sub name 8 (String.length name - 8)) ]
                                                  | name -> [ `String name ])
                                                (String.split_on_char ',' refs)) );
                                       ])
                              | _ -> None)
                            (lines output)) );
                   ])
               (run root
                  [ "log"; "-n"; string_of_int (Tool.number arguments "limit" ~default:20); "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s" ])));
    };
    {
      name = "git_diff";
      about = "A file as in the last commit and as in the working tree.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Path from the project root" ];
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
               (Result.bind (Tool.argument arguments "path") Files.inside)));
    };
    {
      name = "git_branches";
      about = "The local branches and the current one.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map_error failure
            (Result.map
               (fun output ->
                 let branches = lines output in
                 let current = List.find_opt (String.starts_with ~prefix:"* ") branches in
                 `Assoc
                   [
                     ("current", `String (Option.fold ~none:"" ~some:(fun b -> String.sub b 2 (String.length b - 2)) current));
                     ("branches", `List (List.map (fun b -> `String (String.trim (String.sub b 2 (String.length b - 2)))) branches));
                   ])
               (run root [ "branch"; "--list" ])));
    };
    {
      name = "git_diff_staged";
      about = "A file as in the last commit and as in the index (what the commit will hold).";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.map
               (fun path ->
                 file_pair path (Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ])) (Result.value ~default:"" (run root [ "show"; ":" ^ path ])))
               (Result.bind (Tool.argument arguments "path") Files.inside)));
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
                         ("paths", `List (List.map (fun path -> `String path) paths));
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
      about = "Commit the index with a message.";
      access = Tool.Changes;
      fields = [ Tool.required "message" `String "The commit message" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "message") (fun message ->
                 if String.trim message = "" then Error (`Git Empty_message)
                 else
                   Result.bind (run root [ "commit"; "-m"; message ]) (fun _ ->
                       Result.bind (run root [ "log"; "-1"; "--format=%h%x1f%s" ]) (fun output ->
                           match String.split_on_char '\x1f' (String.trim output) with
                           | [ hash; subject ] -> Ok (`Assoc [ ("hash", `String hash); ("subject", `String subject) ])
                           | _ -> Error (`Git Committed_unread))))));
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
                 Result.map (fun _ -> `Assoc [ ("branch", `String name) ]) (run root [ "switch"; name ]))));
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
      fields = [ Tool.required "path" `String "Path from the project root" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Result.bind (Tool.argument arguments "path") Files.inside) (fun path ->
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
      name = "git_show";
      about = "A commit: author, date, subject and the files it changed.";
      access = Tool.Reads;
      fields = [ Tool.required "hash" `String "A commit hash or reference" ];
      run =
        (fun arguments ->
          Result.map_error failure
            (Result.bind (Tool.argument arguments "hash") (fun hash ->
                 if hash = "" || hash.[0] = '-' then Error (`Git (Bad_commit hash))
                 else
                   Result.bind (run root [ "show"; "--no-patch"; "--format=%h%x1f%an%x1f%ar%x1f%s"; hash; "--" ]) (fun header ->
                       Result.bind (run root [ "diff-tree"; "--root"; "--no-commit-id"; "-r"; "-M"; "--name-status"; hash; "--" ]) (fun changes ->
                           match String.split_on_char '\x1f' (String.trim header) with
                           | [ hash; author; date; subject ] ->
                               let named code =
                                 match code.[0] with
                                 | 'A' -> "added"
                                 | 'D' -> "deleted"
                                 | 'R' -> "renamed"
                                 | 'C' -> "copied"
                                 | _ -> "modified"
                               in
                               Ok
                                 (`Assoc
                                    [
                                      ("hash", `String hash);
                                      ("author", `String author);
                                      ("date", `String date);
                                      ("subject", `String subject);
                                      ( "files",
                                        `List
                                          (List.filter_map
                                             (fun line ->
                                               match String.split_on_char '\t' line with
                                               | code :: first :: rest ->
                                                   Some
                                                     (`Assoc
                                                        [ ("path", `String (List.fold_left (fun _ name -> name) first rest)); ("status", `String (named code)) ])
                                               | _ -> None)
                                             (lines changes)) );
                                    ])
                           | _ -> Error (`Git (Unparsed_commit hash)))))));
    };
  ]
