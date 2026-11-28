open QCheck2

let root = Filename.temp_dir "teaide-pbt-changes" ""
let shell command = ignore (Sys.command (Printf.sprintf "cd %s && %s >/dev/null 2>&1" (Filename.quote root) command))
let tools = Git.tools root

let call name arguments =
  let tool = List.find (fun (tool : Tool.t) -> tool.name = name) tools in
  Result.map_error (fun (failure : Tool.failure) -> failure.code) (tool.run (`Assoc arguments))

let git arguments = Result.value ~default:"" (Git.run root arguments)
let names = [ "a.ml"; "lib/b c.ml"; "é.txt" ]

let write path text =
  let full = Filename.concat root path in
  if not (Sys.file_exists (Filename.dirname full)) then Sys.mkdir (Filename.dirname full) 0o755;
  Out_channel.with_open_bin full (fun channel -> Out_channel.output_string channel text)

let read path = match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with exception Sys_error _ -> "" | text -> text
let line = Gen.oneof_list [ "a"; "b"; "c"; ""; "é 😀"; "@@ -1 +1 @@"; "-x"; "+y"; " "; "let f x = x" ]
let joined (lines, ending) = match lines with [] -> "" | _ -> String.concat "\n" lines ^ ending

let edit =
  let open Gen in
  let ending = oneof_list [ "\n"; "" ] in
  list_size (int_range 0 18) line >>= fun before ->
  let changed =
    flatten_list
      (List.map
         (fun kept -> oneof_weighted [ (6, pure [ kept ]); (1, pure []); (1, map (fun fresh -> [ fresh ]) line); (1, map (fun fresh -> [ kept; fresh ]) line) ])
         before)
  in
  map2 (fun before after -> (joined before, joined after)) (pair (pure before) ending) (pair (map List.concat changed) ending)

(** A scenario: each file's committed and working text, the hunks staged by their place among the unstaged ones, and an untracked file. *)
type scenario = { files : (string * (string * string)) list; staging : int list; untracked : string option }

let scenario =
  let open Gen in
  map3
    (fun edits staging untracked -> { files = List.combine names edits; staging; untracked })
    (list_size (pure (List.length names)) edit)
    (list_size (int_range 0 4) (int_range 0 6))
    (option (map joined (pair (list_size (int_range 1 4) line) (pure "\n"))))

let print { files; staging; untracked } =
  String.concat "; " (List.map (fun (path, (before, after)) -> Printf.sprintf "%s: %S -> %S" path before after) files)
  ^ Printf.sprintf " | staged %s | untracked %s" (String.concat "," (List.map string_of_int staging)) (Option.value ~default:"none" untracked)

let member = Yojson.Safe.Util.member
let text json = Yojson.Safe.Util.to_string json
let list json = Yojson.Safe.Util.to_list json

let changes () = match call "git_changes" [] with Ok json -> list (member "files" json) | Error code -> Test.fail_reportf "git_changes: %s" code
let entry path = List.find_opt (fun file -> text (member "path" file) = path) (changes ())

let staged_in order =
  List.iter
    (fun at ->
      match List.filter_map (fun file -> match member "unstaged" file with `Null -> None | side -> Some (text (member "path" file), list (member "hunks" side))) (changes ()) with
      | [] -> ()
      | sides ->
          let path, hunks = List.nth sides (at mod List.length sides) in
          Option.iter
            (fun hunk -> ignore (call "git_stage_hunk" [ ("path", `String path); ("index", member "index" hunk); ("header", member "header" hunk) ]))
            (List.nth_opt hunks (match hunks with [] -> 0 | _ -> at mod List.length hunks)))
    order

let arranged { files; staging; untracked } =
  shell "rm -rf * .[!.]* 2>/dev/null; true";
  shell "git init -q -b main && git config user.name T && git config user.email t@example.com && git config core.autocrlf false";
  List.iter (fun (path, (before, _)) -> write path before) files;
  shell "git add -A && git commit -qm base --allow-empty";
  List.iter (fun (path, (_, after)) -> write path after) files;
  Option.iter (write "new file.txt") untracked;
  staged_in staging

let lines text = match List.rev (String.split_on_char '\n' text) with "" :: rest -> List.rev rest | all -> List.rev all

let rebuilt before hunks =
  List.fold_right
    (fun hunk old ->
      let texts kinds = List.filter_map (fun line -> if List.mem (text (member "kind" line)) kinds then Some (text (member "text" line)) else None) (list (member "lines" hunk)) in
      let count = Yojson.Safe.Util.to_int (member "oldLines" hunk) in
      let start = Yojson.Safe.Util.to_int (member "oldStart" hunk) - if count = 0 then 0 else 1 in
      List.filteri (fun at _ -> at < start) old @ texts [ "context"; "added" ] @ List.filteri (fun at _ -> at >= start + count) old)
    hunks (lines before)

let sides_match file =
  let path = text (member "path" file) in
  let ends side = match member "texts" side with `Assoc _ as texts when text (member "tag" texts) = "shown" -> Some (text (member "before" texts), text (member "after" texts)) | _ -> None in
  let quiet arguments = match Git.run root arguments with Ok _ -> `Same | Error _ -> `Differs in
  let tracked = match Git.run root [ "ls-files"; "--error-unmatch"; "--"; path ] with Ok _ -> `Tracked | Error _ -> `Untracked in
  let staged_expected = match tracked with `Untracked -> `Same | `Tracked -> quiet [ "diff"; "--cached"; "--quiet"; "--"; path ] in
  let unstaged_expected = match tracked with `Untracked -> `Differs | `Tracked -> quiet [ "diff"; "--quiet"; "--"; path ] in
  let checked name side expected before after =
    match (side, expected) with
    | `Null, `Same -> true
    | `Null, `Differs -> Test.fail_reportf "%s of %s is missing" name path
    | _, `Same -> Test.fail_reportf "%s of %s is listed with no change on it" name path
    | side, `Differs -> (
        match ends side with
        | None -> Test.fail_reportf "%s of %s has no texts" name path
        | Some (from, to_) ->
            (from = before || Test.fail_reportf "%s of %s starts at %S, git has %S" name path from before)
            && (to_ = after || Test.fail_reportf "%s of %s ends at %S, git has %S" name path to_ after)
            && (rebuilt from (list (member "hunks" side)) = lines to_ || Test.fail_reportf "the hunks of %s of %s do not rebuild it" name path))
  in
  let index = match tracked with `Tracked -> git [ "show"; ":" ^ path ] | `Untracked -> "" in
  checked "the staged side" (member "staged" file) staged_expected (git [ "show"; "HEAD:" ^ path ]) index
  && checked "the unstaged side" (member "unstaged" file) unstaged_expected index (read path)

let () =
  let count = Pbt.count 10 in
  at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)));
  Pbt.run
    [
      Test.make ~name:"git_changes lists exactly the files git status has, each side once, at both of its ends, its hunks rebuilding it" ~count ~print scenario
        (fun scenario ->
          arranged scenario;
          let listed = List.sort compare (List.map (fun file -> text (member "path" file)) (changes ())) in
          let expected = List.sort compare (List.filter (fun path -> path <> "") (String.split_on_char '\000' (git [ "status"; "--porcelain=v1"; "-z"; "-uall" ]))) in
          let paths = List.map (fun record -> String.sub record 3 (String.length record - 3)) expected in
          (listed = List.sort compare paths || Test.fail_reportf "listed %s, git status has %s" (String.concat "," listed) (String.concat "," paths))
          && List.for_all sides_match (changes ()));
      Test.make ~name:"untracked build output (_build/, node_modules/) at any depth is left out of git_changes and named; nothing else is" ~count
        ~print:(fun (scenario, (chosen, tracked)) -> print scenario ^ " | output " ^ String.concat "," chosen ^ " | tracked build file " ^ string_of_bool tracked)
        (Gen.pair scenario
           (Gen.pair
              (Gen.list_size (Gen.int_range 0 5)
                 (Gen.oneof_list [ "_build/default/a.ml"; "_build/log"; "node_modules/x/index.js"; "lib/_build/log"; "lib/node_modules/y/z.js"; "build/x.js"; "my_build/x"; "node_modules_old/z"; "lib/_build" ]))
              Gen.bool))
        (fun (scenario, (chosen, tracked)) ->
          arranged scenario;
          if tracked then (
            write "_build/kept.ml" "kept\n";
            shell "git add -f _build/kept.ml && git commit -qm kept";
            write "_build/kept.ml" "changed\n");
          let chosen = List.filter (fun path -> not (List.exists (fun other -> other <> path && String.starts_with ~prefix:(path ^ "/") other) chosen)) chosen in
          List.iter (fun path -> shell ("mkdir -p " ^ Filename.quote (Filename.dirname path)); write path "out\n") chosen;
          let folder path =
            let rec within kept = function
              | [] | [ _ ] -> None
              | ("_build" | "node_modules") as name :: _ -> Some (String.concat "/" (List.rev (name :: kept)) ^ "/")
              | segment :: rest -> within (segment :: kept) rest
            in
            within [] (String.split_on_char '/' path)
          in
          match call "git_changes" [] with
          | Error code -> Test.fail_reportf "git_changes: %s" code
          | Ok json ->
              let listed = List.map (fun file -> text (member "path" file)) (list (member "files" json)) in
              let left_out = List.map text (list (member "left_out" json)) in
              let expected_out = List.sort_uniq compare (List.filter_map folder chosen) in
              List.for_all (fun path -> Option.is_none (folder path) || Test.fail_reportf "%s is listed" path) (List.filter (fun path -> path <> "_build/kept.ml") listed)
              && ((not tracked) || List.mem "_build/kept.ml" listed || Test.fail_reportf "the tracked _build/kept.ml is not listed")
              && List.for_all (fun path -> Option.is_some (folder path) || List.mem path listed || Test.fail_reportf "%s is missing" path) chosen
              && (left_out = expected_out || Test.fail_reportf "left out [%s], expected [%s]" (String.concat "," left_out) (String.concat "," expected_out)));
      Test.make ~name:"staging every hunk git_changes lists, last first, stages the file whole; unstaging them all takes it back" ~count ~print scenario
        (fun scenario ->
          arranged scenario;
          List.for_all
            (fun path ->
              let on side = Option.fold ~none:`Null ~some:(fun file -> member side file) (entry path) in
              let each side tool =
                List.iter
                  (fun hunk -> ignore (call tool [ ("path", `String path); ("index", member "index" hunk); ("header", member "header" hunk) ]))
                  (List.rev (match on side with `Null -> [] | found -> list (member "hunks" found)))
              in
              each "unstaged" "git_stage_hunk";
              (on "unstaged" = `Null || Test.fail_reportf "%s still has unstaged changes" path)
              && (git [ "show"; ":" ^ path ] = read path || Test.fail_reportf "the index of %s is not the working tree" path)
              &&
              (each "staged" "git_unstage_hunk";
               on "staged" = `Null || Test.fail_reportf "%s still has staged changes" path))
            (List.map fst scenario.files));
      Test.make ~name:"git_preview brings a branch's files as they forked and as on the branch; once merged it is no longer incoming" ~count
        ~print:(fun (edits, _) -> String.concat "; " (List.map (fun (before, after) -> Printf.sprintf "%S -> %S" before after) edits))
        (Gen.pair (Gen.list_size (Gen.pure (List.length names)) edit) (Gen.int_range 1 3))
        (fun (edits, commits) ->
          let files = List.combine names edits in
          arranged { files = List.map (fun (path, (before, _)) -> (path, (before, before))) files; staging = []; untracked = None };
          shell "git switch -q -c teaide/g7";
          List.iteri
            (fun at (path, (_, after)) ->
              write path after;
              shell (Printf.sprintf "git add -A && git commit -qm 'part %d' --allow-empty" (at mod commits)))
            files;
          shell "git switch -q main";
          let incoming () = match call "git_incoming" [ ("prefix", `String "teaide/") ] with Ok json -> list (member "incoming" json) | Error code -> Test.fail_reportf "git_incoming: %s" code in
          let changed = List.filter (fun (_, (before, after)) -> before <> after) files in
          let listed = match incoming () with [ only ] -> text (member "name" only) = "teaide/g7" | [] -> changed = [] | _ -> false in
          (listed || Test.fail_reportf "git_incoming lists %d branches" (List.length (incoming ())))
          && (match call "git_preview" [ ("branch", `String "teaide/g7") ] with
             | Error code -> Test.fail_reportf "git_preview: %s" code
             | Ok preview ->
                 let previewed = List.map (fun file -> (text (member "path" file), member "texts" file)) (list (member "files" preview)) in
                 (List.sort compare (List.map fst previewed) = List.sort compare (List.map fst changed) || Test.fail_reportf "previewed %s" (String.concat "," (List.map fst previewed)))
                 && List.for_all
                      (fun (path, texts) ->
                        let before, after = List.assoc path files in
                        (text (member "before" texts), text (member "after" texts)) = (before, after) || Test.fail_reportf "%s is previewed wrong" path)
                      previewed)
          && (ignore (call "git_merge" [ ("branch", `String "teaide/g7") ]);
              incoming () = [] || Test.fail_reportf "teaide/g7 is still incoming after the merge"));
    ]
