open QCheck2

let paths = [ "a.txt"; "é.txt"; "dir/b c.txt" ]
let base = List.map (fun path -> (path, "base\n")) paths

let changes =
  Gen.(
    map (List.combine paths)
      (list_size
         (pure (List.length paths))
         (oneof_weighted
            [ (3, pure `Keep); (3, map (fun text -> `Write (text ^ "\n")) (oneof_list [ "one"; "two"; "é 😀" ])); (1, pure `Delete) ])))

let print_changes changes =
  String.concat ", "
    (List.map
       (fun (path, change) -> path ^ match change with `Keep -> " kept" | `Delete -> " deleted" | `Write text -> Printf.sprintf " = %S" text)
       changes)

let after changes files =
  List.filter_map
    (fun path ->
      match List.assoc path changes with
      | `Keep -> Option.map (fun text -> (path, text)) (List.assoc_opt path files)
      | `Delete -> None
      | `Write text -> Some (path, text))
    paths

let read directory =
  List.filter_map
    (fun path ->
      match In_channel.with_open_bin (Filename.concat directory path) In_channel.input_all with
      | text -> Some (path, text)
      | exception Sys_error _ -> None)
    paths

let apply directory changes =
  List.iter
    (fun (path, change) ->
      let full = Filename.concat directory path in
      match change with
      | `Keep -> ()
      | `Delete -> Sys.remove full
      | `Write text -> Out_channel.with_open_bin full (fun channel -> output_string channel text))
    changes

let ok outcome =
  match Lwt_main.run outcome with Ok value -> value | Error (`Worktree error) -> Test.fail_reportf "%s" (Worktree.report error)

let () =
  let count = Pbt.count 5 in
  Pbt.run
    [
      Test.make ~name:"two agents' edits merge or conflict as their files overlap, resolve both ways, and leave the checkout alone"
        ~count
        ~print:(fun (first, second, side) ->
          Printf.sprintf "first: %s\nsecond: %s\nkeeping %s" (print_changes first) (print_changes second)
            (match side with Protocol.Theirs -> "theirs" | Ours -> "ours"))
        Gen.(triple changes changes (oneof_list Protocol.[ Theirs; Ours ]))
        (fun (first, second, side) ->
          let repo = Filename.temp_dir "teaide-pbt-worktree" "" in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote repo))) @@ fun () ->
          Sys.mkdir (Filename.concat repo "dir") 0o755;
          apply repo (List.map (fun (path, text) -> (path, `Write text)) base);
          ignore
            (Sys.command
               (Printf.sprintf
                  "cd %s && git init -q -b main && git -c user.name=T -c user.email=t@example.com add -A && git -c user.name=T -c user.email=t@example.com commit -qm base"
                  (Filename.quote repo)));
          let goal = ok (Worktree.opened ~project:repo ~base:Head ~name:"g1") in
          let one = ok (Worktree.branched goal ~name:"g1-a1") and two = ok (Worktree.branched goal ~name:"g1-a2") in
          apply (Worktree.directory one) first;
          apply (Worktree.directory two) second;
          ok (Worktree.committed one ~message:"first");
          ok (Worktree.committed two ~message:"second");
          let clashing =
            List.filter
              (fun path -> List.assoc path first <> `Keep && List.assoc path second <> `Keep && List.assoc path first <> List.assoc path second)
              paths
          in
          let settled = List.map (fun (path, change) -> (path, if List.mem path clashing && side = Protocol.Ours then `Keep else change)) second in
          let expected = after settled (after first base) in
          (match ok (Worktree.merged ~into:goal one) with Merged _ -> () | Conflicted _ -> Test.fail_report "the first merge conflicted");
          (match (ok (Worktree.merged ~into:goal two), clashing) with
          | Merged _, [] -> ()
          | Conflicted files, _ :: _ when List.sort compare files = List.sort compare clashing -> ignore (ok (Worktree.resolved ~into:goal two side))
          | Conflicted files, _ -> Test.fail_reportf "conflicted on %s, expected %s" (String.concat ", " files) (String.concat ", " clashing)
          | Merged _, _ :: _ -> Test.fail_report "merged over a clash");
          let status = Unix.open_process_in (Printf.sprintf "cd %s && git status --porcelain && git rev-list --count HEAD" (Filename.quote repo)) in
          let untouched = In_channel.input_all status in
          ignore (Unix.close_process_in status);
          (read (Worktree.directory goal) = expected
          || Test.fail_reportf "the goal branch holds %s"
               (String.concat ", " (List.map (fun (path, text) -> Printf.sprintf "%s = %S" path text) (read (Worktree.directory goal)))))
          && ((read repo = base && untouched = "1\n") || Test.fail_reportf "the person's checkout changed: %s" untouched));
      Test.make ~name:"agents branched from one goal at the same time each get their worktree" ~count
        Gen.(int_range 4 12)
        (fun agents ->
          let repo = Filename.temp_dir "teaide-pbt-worktrees" "" in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote repo))) @@ fun () ->
          Sys.mkdir (Filename.concat repo "dir") 0o755;
          apply repo (List.map (fun (path, text) -> (path, `Write text)) base);
          ignore
            (Sys.command
               (Printf.sprintf
                  "cd %s && git init -q -b main && git -c user.name=T -c user.email=t@example.com add -A && git -c user.name=T -c user.email=t@example.com commit -qm base"
                  (Filename.quote repo)));
          let goal = ok (Worktree.opened ~project:repo ~base:Head ~name:"g1") in
          let trees =
            ok
              (Lwt.map
                 (fun results -> List.fold_right (fun result trees -> Result.bind result (fun tree -> Result.map (fun trees -> tree :: trees) trees)) results (Ok []))
                 (Lwt_list.map_p (fun index -> Worktree.branched goal ~name:(Printf.sprintf "g1-a%d" index)) (List.init agents Fun.id)))
          in
          List.length trees = agents && List.for_all (fun tree -> read (Worktree.directory tree) = base) trees);
    ]
