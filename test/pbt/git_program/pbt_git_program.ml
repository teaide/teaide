(* Git, run from one place (core/git_program): over any PATH of folders that hold an executable git, a git that
   cannot run, a folder named git or nothing, the lookup answers the first executable git and Not_installed when
   there is none; and no other source of the core or of teaide-mcp starts git by itself. *)
open QCheck2

(** What a folder of the PATH holds under the name git. *)
type held = Runnable | Not_runnable | Folder | Nothing [@@deriving show { with_path = false }]

let () =
  let made = ref 0 in
  let built folders =
    incr made;
    let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "pbt-git-%d-%d" (Unix.getpid ()) !made) in
    Unix.mkdir scratch 0o755;
    List.mapi
      (fun index held ->
        let dir = Filename.concat scratch (string_of_int index) in
        Unix.mkdir dir 0o755;
        let git = Filename.concat dir "git" in
        let file mode = Out_channel.with_open_gen [ Open_wronly; Open_creat ] mode git (fun channel -> output_string channel "#!/bin/sh\n") in
        (match held with Runnable -> file 0o755 | Not_runnable -> file 0o644 | Folder -> Unix.mkdir git 0o755 | Nothing -> ());
        (dir, held))
      folders
  in
  let empty =
    lazy
      (let folder = Filename.temp_dir "pbt-git-empty-" "" in
       ignore (Lwt_main.run (Git_program.run [ "init"; "-q"; "--bare"; folder ]));
       folder)
  in
  let spawns root =
    let rec sources dir =
      match Sys.readdir dir with
      | exception Sys_error _ -> []
      | names ->
          List.concat_map
            (fun name ->
              let path = Filename.concat dir name in
              match (Filename.extension name, name) with
              | ".ml", _ -> [ path ]
              | _, ("_build" | "test") -> []
              | _ when String.starts_with ~prefix:"." name -> []
              | _ -> ( match Sys.is_directory path with true -> sources path | false | (exception Sys_error _) -> []))
            (List.sort compare (Array.to_list names))
    in
    let starters = [ "Lwt_process."; "open_process"; "create_process"; "Child_output.read"; "Program.run"; "Sys.command" ] in
    let mentions line word =
      let size = String.length word in
      let rec from at = at + size <= String.length line && (String.sub line at size = word || from (at + 1)) in
      from 0
    in
    List.concat_map
      (fun path ->
        if Filename.basename (Filename.dirname path) = "git_program" then []
        else
          List.filter_map
            (fun (number, line) -> if mentions line "\"git\"" && List.exists (mentions line) starters then Some (Printf.sprintf "%s:%d" path number) else None)
            (List.mapi (fun index line -> (index + 1, line)) (In_channel.with_open_bin path In_channel.input_lines)))
      (sources (Filename.concat root "core") @ sources (Filename.concat root "integrations"))
  in
  Pbt.run
    [
      Test.make ~name:"git is the first runnable git on the PATH, and Not_installed when none is" ~count:(Pbt.count 100)
        ~print:(fun folders -> String.concat ", " (List.map show_held folders))
        Gen.(list_size (int_range 0 5) (oneof_list [ Runnable; Not_runnable; Folder; Nothing ]))
        (fun folders ->
          let dirs = built folders in
          let expected = List.find_map (fun (dir, held) -> match held with Runnable -> Some (Filename.concat dir "git") | Not_runnable | Folder | Nothing -> None) dirs in
          match (Git_program.located (Some (String.concat ":" (List.map fst dirs))), expected) with
          | Ok found, Some wanted -> String.equal found wanted
          | Error (`Git_program Git_program.Not_installed), None -> true
          | Ok found, None -> Test.fail_reportf "found %s on a PATH with no runnable git" found
          | Error _, Some wanted -> Test.fail_reportf "missed %s" wanted);
      Test.make ~name:"git answers a question of any length" ~count:(Pbt.count 8) ~print:Print.int (Gen.int_range 1 20_000) (fun lines ->
          let input = String.concat "" (List.init lines (Printf.sprintf "no-such-object-of-this-repository-%d\n")) in
          match
            Lwt_main.run (Duration.timeout (Duration.of_seconds 10.) ~late:None (Lwt.map Option.some (Git_program.run ~input [ "-C"; Filename.get_temp_dir_name (); "--git-dir=" ^ Lazy.force empty; "cat-file"; "--batch-check" ])))
          with
          | Some (Ok { out; _ }) -> List.length (String.split_on_char '\n' out) = lines + 1 || Test.fail_report "lines are missing"
          | Some (Error _) -> Test.fail_report "git is not here"
          | None -> Test.fail_report "git and TeaIDE wait for each other");
      Test.make ~name:"only core/git_program starts git" ~count:1 Gen.unit (fun () ->
          match spawns Sys.argv.(1) with [] -> true | found -> Test.fail_reportf "git started outside core/git_program at %s" (String.concat ", " found));
    ]
