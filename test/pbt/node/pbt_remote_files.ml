open QCheck2

(** What a generated commit does to one file of the pool. *)
type op = Write of string | Remove

(** What goes wrong while it lands: nothing, a folder where one of its files goes, or the ssh link dropping after that
    many requests reached the remote daemon. *)
type fault = Clean | Folder_at of int | Drops_after of int

let pool = [| "a.txt"; "lib/b.ml"; "lib/deep/c.ml"; "d.txt"; "e/f.txt" |]

let rec listed root relative =
  match Sys.readdir (Filename.concat root relative) with
  | exception Sys_error _ -> []
  | names ->
      List.concat_map
        (fun name ->
          let path = match relative with "" -> name | _ -> relative ^ "/" ^ name in
          match Sys.is_directory (Filename.concat root path) with
          | true -> (path ^ "/", "") :: listed root path
          | false -> [ (path, In_channel.with_open_bin (Filename.concat root path) In_channel.input_all) ])
        (List.sort compare (Array.to_list names))

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "a commit to a machine's folder lands whole or not at all: a file it cannot place or an ssh link that drops \
           midway leaves every file as it was, with no temporary file or new folder behind"
        ~count:(Pbt.count 200)
        ~print:(fun (seeded, ops, fault) ->
          Printf.sprintf "seeded %s; %s; %s"
            (String.concat "," (List.map string_of_int seeded))
            (String.concat "; " (List.map (fun (index, op) -> pool.(index) ^ match op with Write text -> " := " ^ text | Remove -> " removed") ops))
            (match fault with Clean -> "clean" | Folder_at at -> Printf.sprintf "a folder at op %d" at | Drops_after count -> Printf.sprintf "drops after %d requests" count))
        Gen.(
          triple
            (list_size (int_range 0 5) (int_range 0 4))
            (list_size (int_range 1 5)
               (pair (int_range 0 4) (oneof [ map (fun text -> Write text) (string_size ~gen:(char_range 'a' 'e') (int_range 0 6)); pure Remove ])))
            (oneof [ pure Clean; map (fun at -> Folder_at at) (int_range 0 4); map (fun count -> Drops_after count) (int_range 0 8) ]))
        (fun (seeded, ops, fault) ->
          let project = Filename.temp_dir "teaide-remote-project" "" and folder = Filename.temp_dir "teaide-remote-files" "" in
          let ops = List.fold_left (fun kept (index, op) -> List.filter (fun (other, _) -> other <> index) kept @ [ (index, op) ]) [] ops in
          let blocked = match fault with Folder_at at -> Option.map fst (List.nth_opt ops (at mod List.length ops)) | Clean | Drops_after _ -> None in
          let ops = List.map (fun (index, op) -> match (Some index = blocked, op) with true, Remove -> (index, Write "x") | _, _ -> (index, op)) ops in
          let rec folders directory =
            match Sys.file_exists directory with
            | true -> ()
            | false ->
                folders (Filename.dirname directory);
                Sys.mkdir directory 0o755
          in
          List.iter
            (fun index ->
              let file = Filename.concat folder pool.(index) in
              folders (Filename.dirname file);
              Out_channel.with_open_bin file (fun channel -> Out_channel.output_string channel ("old " ^ pool.(index))))
            (List.filter (fun index -> Some index <> blocked) seeded);
          Option.iter (fun index -> folders (List.fold_left Filename.concat folder [ pool.(index); "inside" ])) blocked;
          let before = listed folder "" in
          let reached = ref 0 in
          let root =
            Result.get_ok
              (Tools.served ~name:"work" (fun ~caller:_ request ->
                   match fault with
                   | Drops_after count when !reached >= count -> Lwt.return (Scheme.Unavailable "the ssh link to work is down")
                   | Drops_after _ | Clean | Folder_at _ ->
                       incr reached;
                       Lwt.map
                         (fun response -> Result.get_ok (Node.Files.response_of_json (Node.Files.response_to_json response)))
                         (Node.Files.answered ~folder (Result.get_ok (Node.Files.request_of_json (Node.Files.request_to_json request))))))
          in
          let os, _ = Result.get_ok (Os.rooting root (Os.granted project ~net:[])) in
          let now index = List.assoc_opt pool.(index) before in
          let changes =
            List.map
              (fun (index, op) ->
                {
                  Tools.path = Result.get_ok (Tools.Path.of_rooted ("/work/" ^ pool.(index)));
                  before = (match Some index = blocked with true -> None | false -> now index);
                  after = (match op with Write text -> Some text | Remove -> None);
                })
              (List.filter (fun (index, op) -> match (op, now index) with Remove, None -> false | _ -> true) ops)
          in
          let committed = Lwt_main.run (Tools.commit (Os.workspace os) changes) in
          let after = listed folder "" in
          let whole =
            List.for_all
              (fun (change : Tools.change) ->
                let written = (change.path :> string) in
                List.assoc_opt (String.sub written 6 (String.length written - 6)) after = change.after)
              changes
            && List.for_all (fun (path, _) -> not (Filename.check_suffix path ".teaide-commit" || Filename.check_suffix path ".teaide-was")) after
          in
          match (committed, changes, fault) with
          | Ok (), _, (Clean | Drops_after _) -> whole || Test.fail_reportf "the commit answered done and the folder does not hold it"
          | Ok (), [], Folder_at _ -> true
          | Ok (), _ :: _, Folder_at _ -> Test.fail_reportf "a commit with a folder in a file's place answered done"
          | Error _, _, Clean -> Test.fail_reportf "a clean commit failed"
          | Error _, _, (Folder_at _ | Drops_after _) -> after = before || Test.fail_reportf "a failed commit changed the folder");
    ]
