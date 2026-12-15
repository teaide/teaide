open QCheck2

let root = Filename.temp_dir "teaide-pbt-hunks" ""
let shell command = ignore (Sys.command (Printf.sprintf "cd %s && %s >/dev/null 2>&1" (Filename.quote root) command))
let write text = Out_channel.with_open_bin (Filename.concat root "f.txt") (fun channel -> Out_channel.output_string channel text)
let tools = Git.tools root

let call name arguments =
  let tool = List.find (fun (tool : Tool.t) -> tool.name = name) tools in
  Result.map_error (fun (failure : Tool.failure) -> failure.code) (tool.run ((`Assoc (("path", `String "f.txt") :: arguments) : Yojson.Basic.t) :> Yojson.Safe.t))

let git arguments = Result.value ~default:"<error>" (Git.run root arguments)

let line = Gen.oneof_list [ "a"; "b"; "c"; ""; "é 😀"; "@@ -1 +1 @@"; "-x"; "+y"; "\\ No newline at end of file"; " "; "diff --git a/f.txt b/f.txt"; "x\r" ]

let joined (lines, ending) = match lines with [] -> "" | _ -> String.concat "\n" lines ^ ending

let edit =
  let open Gen in
  let ending = oneof_list [ "\n"; "" ] in
  list_size (int_range 0 25) line >>= fun before ->
  let changed =
    flatten_list
      (List.map
         (fun kept -> oneof_weighted [ (6, pure [ kept ]); (1, pure []); (1, map (fun fresh -> [ fresh ]) line); (1, map (fun fresh -> [ kept; fresh ]) line) ])
         before)
  in
  map2 (fun before after -> (joined before, joined after)) (pair (pure before) ending) (pair (map List.concat changed) ending)

let print (before, after) = Printf.sprintf "%S -> %S" before after

let committed before after =
  write before;
  shell "git add -A && git commit -qm base --allow-empty";
  write after

let hunks side =
  match call "git_hunks" [ ("staged", `Bool (side = `Staged)) ] with
  | Ok json -> Yojson.Basic.Util.(to_list (member "hunks" json))
  | Error code -> Test.fail_reportf "git_hunks: %s" code

let each_hunk side tool =
  List.for_all
    (fun index -> Result.is_ok (call tool [ ("index", `Int index) ]) || Test.fail_reportf "%s refused hunk %d" tool index)
    (List.rev (List.init (List.length (hunks side)) Fun.id))

let () =
  shell "git init -q -b main && git config user.name T && git config user.email t@example.com && git config core.autocrlf false";
  let count = Pbt.count 12 in
  at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root)));
  Pbt.run
    [
      Test.make ~name:"the hunks of a file rebuild its new lines from its old ones" ~count ~print edit (fun (before, after) ->
          committed before after;
          let lines text = match List.rev (String.split_on_char '\n' text) with "" :: rest -> List.rev rest | all -> List.rev all in
          let open Yojson.Basic.Util in
          let rebuilt =
            List.fold_right
              (fun hunk old ->
                let texts kinds =
                  List.filter_map
                    (fun line -> if List.mem (to_string (member "kind" line)) kinds then Some (to_string (member "text" line)) else None)
                    (to_list (member "lines" hunk))
                in
                let count = to_int (member "oldLines" hunk) in
                let start = to_int (member "oldStart" hunk) - if count = 0 then 0 else 1 in
                (List.filteri (fun at _ -> at < start) old = List.filteri (fun at _ -> at < start) old
                 && List.filteri (fun at _ -> at >= start && at < start + count) old = texts [ "context"; "removed" ]
                 || Test.fail_reportf "hunk %s does not sit on the old lines" (to_string (member "header" hunk)))
                |> fun _ -> List.filteri (fun at _ -> at < start) old @ texts [ "context"; "added" ] @ List.filteri (fun at _ -> at >= start + count) old)
              (hunks `Unstaged) (lines before)
          in
          rebuilt = lines after || Test.fail_reportf "rebuilt %s" (String.concat "|" rebuilt));
      Test.make ~name:"staging every hunk puts the new file in the index, unstaging them all takes it back" ~count ~print edit
        (fun (before, after) ->
          committed before after;
          each_hunk `Unstaged "git_stage_hunk"
          && (git [ "show"; ":f.txt" ] = after || Test.fail_reportf "the index holds %S" (git [ "show"; ":f.txt" ]))
          && each_hunk `Staged "git_unstage_hunk"
          && (git [ "show"; ":f.txt" ] = before || Test.fail_reportf "after unstaging the index holds %S" (git [ "show"; ":f.txt" ])));
      Test.make ~name:"discarding every hunk restores the committed file" ~count ~print edit (fun (before, after) ->
          committed before after;
          each_hunk `Unstaged "git_discard_hunk"
          &&
          let now = In_channel.with_open_bin (Filename.concat root "f.txt") In_channel.input_all in
          now = before || Test.fail_reportf "the file holds %S" now);
      Test.make ~name:"line changes count what git diff counts" ~count ~print edit (fun (before, after) ->
          committed before after;
          let open Yojson.Basic.Util in
          let marks = Result.fold ~ok:(fun json -> to_list (member "changes" json)) ~error:(fun _ -> []) (call "git_line_changes" []) in
          let removed = List.fold_left (fun total mark -> total + to_int (member "removed" mark)) 0 marks in
          let added =
            List.fold_left
              (fun total mark -> total + if to_string (member "kind" mark) = "deleted" then 0 else to_int (member "end" mark) - to_int (member "start" mark) + 1)
              0 marks
          in
          match String.split_on_char '\t' (String.trim (git [ "diff"; "--numstat"; "--"; "f.txt" ])) with
          | plus :: minus :: _ -> (string_of_int added, string_of_int removed) = (plus, minus) || Test.fail_reportf "marks +%d -%d, git +%s -%s" added removed plus minus
          | _ -> added = 0 && removed = 0);
    ]
