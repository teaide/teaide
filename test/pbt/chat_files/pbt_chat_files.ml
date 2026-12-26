open QCheck2

(** A file's text in the last commit and on disk, and what a chat's own change of it says it was before. *)
type file = { committed : string option; there : string option; told : string option }

let () =
  let git folder arguments =
    match Lwt_main.run (Git_program.run ([ "-C"; folder; "-c"; "user.name=Fixture"; "-c"; "user.email=fixture@example.invalid" ] @ arguments)) with
    | Ok { status = Unix.WEXITED 0; _ } -> ()
    | Ok { err; _ } -> failwith err
    | Error (`Git_program why) -> failwith (Git_program.explained why)
  in
  let text = Gen.oneof_list [ ""; "one\n"; "one\ntwo\n"; "\208\180\208\176\n"; "no end"; "a\n\nb\n" ] in
  let file = Gen.map3 (fun committed there told -> { committed; there; told }) (Gen.option text) (Gen.option text) (Gen.option text) in
  Pbt.run
    [
      Test.make ~name:"what a checkout holds uncommitted: every file that differs from the last commit, its text then and now, but those a chat's change tells whole"
        ~count:(Pbt.count 25) (Gen.list_size (Gen.int_range 0 6) file) (fun files ->
          let repository = Pbt.temp_dir "teaide-pbt-uncommitted-" in
          let project = Filename.concat repository "app" in
          Sys.mkdir project 0o755;
          let named = List.mapi (fun at file -> (Printf.sprintf "f %d.txt" at, file)) files in
          let write (name, text) = Out_channel.with_open_bin (Filename.concat project name) (fun channel -> output_string channel text) in
          git repository [ "init"; "-q" ];
          List.iter (fun (name, file) -> Option.iter (fun text -> write (name, text)) file.committed) named;
          git repository [ "add"; "-A" ];
          git repository [ "commit"; "-q"; "--allow-empty"; "-m"; "Fixture" ];
          List.iter
            (fun (name, file) ->
              match (file.there, file.committed) with
              | Some text, _ -> write (name, text)
              | None, Some _ -> Sys.remove (Filename.concat project name)
              | None, None -> ())
            named;
          let own =
            List.filter_map
              (fun (file, { told; _ }) ->
                Option.map
                  (fun before : Protocol.chat_change -> { diff = Diff_id "d1"; file; status = Change_modified; before; after = "x"; standing = Change_undecided })
                  told)
              named
          in
          let expected =
            List.filter_map
              (fun (name, { committed; there; told }) ->
                match (committed = there, told = Some (Option.value ~default:"" committed)) with
                | true, _ | false, true -> None
                | false, false -> Some (name, Option.value ~default:"" committed, Option.value ~default:"" there))
              named
          in
          match Chat_files.opened project own with
          | Error (`Chat_files (Chat_files.Gone folder)) -> Test.fail_reportf "%s is gone" folder
          | Ok checkout ->
              List.map (fun (change : Protocol.chat_change) -> (change.file, change.before, change.after)) (Lwt_main.run (Chat_files.uncommitted checkout)) = expected);
      Test.make ~name:"an edit made while the checkout is being read is in the answer to whoever asks after it" ~count:(Pbt.count 10)
        Gen.(pair (int_range 0 30) (int_range 1 5)) (fun (wait, askers) ->
          let project = Pbt.temp_dir "teaide-pbt-reading-" in
          let write name = Out_channel.with_open_bin (Filename.concat project name) (fun channel -> output_string channel name) in
          git project [ "init"; "-q" ];
          git project [ "commit"; "-q"; "--allow-empty"; "-m"; "Fixture" ];
          write "first";
          match Chat_files.opened project [] with
          | Error (`Chat_files (Chat_files.Gone folder)) -> Test.fail_reportf "%s is gone" folder
          | Ok checkout ->
              let asked () = Lwt.map (List.map (fun (change : Protocol.chat_change) -> change.file)) (Chat_files.uncommitted checkout) in
              let early = List.init askers (fun _ -> asked ()) in
              let late =
                Lwt.bind (Lwt_unix.sleep (float_of_int wait /. 1000.)) (fun () ->
                    write "second";
                    asked ())
              in
              let early, late = Lwt_main.run (Lwt.both (Lwt.all early) late) in
              late = [ "first"; "second" ] && List.for_all (List.mem "first") early);
    ]
