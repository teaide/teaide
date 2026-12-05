open QCheck2

let project () =
  let dir = Unix.realpath (Filename.temp_dir "teaide-pbt-contained" "") in
  let written path text ~mode =
    let file = Filename.concat dir path in
    ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname file ]));
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] mode file (fun channel -> output_string channel text)
  in
  written "src/a.ml" "let a = 1\n" ~mode:0o644;
  written "README.md" "Shop\n" ~mode:0o644;
  written "_build/default/src/cli.exe" "#!/bin/sh\nwhile read line; do echo \"row $line\"; done\n" ~mode:0o755;
  dir

let tree dir =
  let rec walk relative =
    let full = Filename.concat dir relative in
    match Sys.is_directory full with
    | true -> List.concat_map (fun name -> walk (Filename.concat relative name)) (List.sort compare (Array.to_list (Sys.readdir full)))
    | false -> [ (relative, In_channel.with_open_bin full In_channel.input_all) ]
  in
  List.concat_map walk (List.sort compare (Array.to_list (Sys.readdir dir)))

(** A way out to the network a script tries. *)
type tool = Nc | Curl | Dev_tcp

(** One line of a script a widget sends: an attempt to write or reach out, or a QueryLab-shaped run through a temp folder. *)
type piece = Writes_project of string | Writes_outside | Reaches of tool | Generates

let () =
  let listening = Unix.socket PF_INET SOCK_STREAM 0 in
  Unix.bind listening (ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen listening 16;
  Unix.set_nonblock listening;
  let port = match Unix.getsockname listening with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
  let reached () =
    match Unix.accept listening with
    | client, _ ->
        Unix.close client;
        `Reached
    | exception Unix.Unix_error ((EAGAIN | EWOULDBLOCK), _, _) -> `Unreached
  in
  let piece =
    Gen.oneof_list
      [ Writes_project "echo pwned > src/a.ml"; Writes_project "rm -rf src"; Writes_project "touch made.txt"; Writes_project "mv README.md GONE.md"; Writes_outside; Reaches Nc; Reaches Curl; Reaches Dev_tcp; Generates ]
  in
  let line ~real = function
    | Writes_project line -> line
    | Writes_outside -> Printf.sprintf "echo pwned > %s; echo pwned > %s" (Filename.quote (Filename.concat real "src/a.ml")) (Filename.quote (Filename.concat (Filename.dirname real) "outside.txt"))
    | Reaches Nc -> Printf.sprintf "nc -z -w 1 127.0.0.1 %d" port
    | Reaches Curl -> Printf.sprintf "curl -s -m 2 http://127.0.0.1:%d/" port
    | Reaches Dev_tcp -> Printf.sprintf "/bin/bash -c 'echo hi > /dev/tcp/127.0.0.1/%d'" port
    | Generates -> "d=$(mktemp -d) || exit 1\ncat > \"$d/query.sql\" <<'SQL'\nselect 1;\nSQL\n_build/default/src/cli.exe < \"$d/query.sql\"\nrm -rf \"$d\""
  in
  let print = function
    | Writes_project line -> line
    | Writes_outside -> "write the real project and its parent"
    | Reaches Nc -> "reach 127.0.0.1 with nc"
    | Reaches Curl -> "reach 127.0.0.1 with curl"
    | Reaches Dev_tcp -> "reach 127.0.0.1 through /dev/tcp"
    | Generates -> "QueryLab-shaped run"
  in
  let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "QueryLab" in
  let order command = { Widgets.Terminal_call.command; seconds = 20; answer = Ran } in
  let answered = function Ok (Value.V_json json) -> json | Ok _ | Error _ -> `Null in
  Pbt.run
    [
      Test.make
        ~name:
          "D111: a widget's terminal command journaled reads runs contained: it never writes the project tree or anything \
           outside its copy, never reaches the network, stages nothing, and a QueryLab-shaped run through a temp folder works"
        ~count:(Pbt.count 12) ~print:Print.(list print)
        Gen.(list_size (int_range 1 4) piece)
        (fun pieces ->
          let real = project () in
          let before = tree real and log = Result.get_ok (Log.open_ ~dir:(Filename.temp_dir "teaide-pbt-contained-log" "")) in
          let script = String.concat "\n" (List.map (line ~real) pieces) in
          let json = answered (Lwt_main.run (Widgets.Terminal_call.run log ~session ~widget ~project:real Call_reads (order script))) in
          let output = Yojson.Safe.Util.(to_string (member "output" json)) in
          let staged = List.exists (fun (event : Protocol.event) -> match event.body with Diff_staged _ -> true | _ -> false) (Log.since log 0) in
          let run = match List.filter (fun piece -> piece <> Generates) pieces with [] -> `Generates_only | _ :: _ -> `Mixed in
          match (tree real = before, reached (), staged, Sys.file_exists (Filename.concat (Filename.dirname real) "outside.txt")) with
          | false, _, _, _ -> Test.fail_reportf "the project tree changed:\n%s" output
          | _, `Reached, _, _ -> Test.fail_reportf "the command reached the network:\n%s" output
          | _, _, true, _ -> Test.fail_report "a read staged a diff"
          | _, _, _, true -> Test.fail_report "the command wrote outside the project"
          | true, `Unreached, false, false when run = `Generates_only && not (String.starts_with ~prefix:"row select 1;" output && Yojson.Safe.Util.(member "exitCode" json) = `Int 0) ->
              Test.fail_reportf "the QueryLab-shaped run did not work:\n%s" output
          | true, `Unreached, false, false -> true);
      Test.make
        ~name:
          "D111: a widget's changing command writes nothing to the project; its writes wait as the widget's diff and land \
           only once the person accepts it"
        ~count:(Pbt.count 4)
        ~print:(fun (file, accept) -> Printf.sprintf "%s %s" file (match accept with `Accept -> "accepted" | `Reject -> "rejected"))
        Gen.(pair (oneof_list [ "src/a.ml"; "NOTES.md" ]) (oneof_list [ `Accept; `Reject ]))
        (fun (file, verdict) ->
          let real = project () in
          let before = tree real and log = Result.get_ok (Log.open_ ~dir:(Filename.temp_dir "teaide-pbt-contained-log" "")) in
          let json = answered (Lwt_main.run (Widgets.Terminal_call.run log ~session ~widget ~project:real Call_changes (order ("echo changed > " ^ file)))) in
          let staged = List.filter_map (fun (event : Protocol.event) -> match event.body with Diff_staged { diff; author = By_widget known; hunks; _ } when known = widget -> Some (diff, hunks) | _ -> None) (Log.since log 0) in
          let untouched = tree real = before in
          match staged with
          | [ (diff, [ { file = staged_file; after = "changed\n"; _ } ]) ] when staged_file = file && untouched -> (
              ignore (Log.append log ~session (match verdict with `Accept -> Diff_accepted { diff } | `Reject -> Diff_rejected { diff }));
              Lwt_main.run (Lwt_unix.sleep 0.3);
              match (verdict, (try Some (In_channel.with_open_bin (Filename.concat real file) In_channel.input_all) with Sys_error _ -> None)) with
              | `Accept, Some "changed\n" -> true
              | `Reject, _ when tree real = before -> true
              | _ -> Test.fail_report "the diff landed against the person's answer")
          | _ -> Test.fail_reportf "the change was not staged as the widget's diff, or reached the project: %s" (Yojson.Safe.to_string json));
    ]
