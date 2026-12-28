open Lwt.Syntax

type t = { scratch : string; executable : string; home : string }

let patience = Duration.of_seconds 25.
let failed t what = QCheck2.Test.fail_reportf "%s (%s)" what t.scratch

let made folders =
  let scratch = Unix.realpath (Filename.temp_dir ~temp_dir:"/tmp" "td" "") in
  let folder name = Filename.concat scratch name in
  List.iter (fun name -> Unix.mkdir (folder name) 0o755) ([ "bin"; "alive"; "www" ] @ folders);
  let executable = folder "bin/teaide" in
  Unix.link (Filename.concat (Sys.getcwd ()) "fake_teaide.exe") executable;
  List.iter
    (fun name -> Out_channel.with_open_bin (folder name) (fun channel -> Out_channel.output_string channel name))
    [ "bin/teaide-mcp"; "www/index.html" ];
  Unix.putenv "FAKE_ALIVE" (folder "alive");
  Unix.putenv "TEAIDE_HOME" (folder "home");
  Unix.putenv "TEAIDE_LIVES_WITH" (string_of_int (Unix.getpid ()));
  Unix.putenv "TEAIDE_REST_LOOK_MS" "20";
  { scratch; executable; home = folder "home" }

let living t =
  let alive = Filename.concat t.scratch "alive" in
  match Array.to_list (Sys.readdir alive) with
  | [] -> []
  | written ->
      let channel = Unix.open_process_args_in "/bin/ps" [| "ps"; "-o"; "pid=,stat=,args="; "-p"; String.concat "," written |] in
      let lines = In_channel.input_lines channel in
      ignore (Unix.close_process_in channel);
      List.filter_map
        (fun line ->
          match List.filter (( <> ) "") (String.split_on_char ' ' line) with
          | pid :: stat :: program :: _ when String.starts_with ~prefix:t.scratch program && not (String.starts_with ~prefix:"Z" stat) ->
              Some (int_of_string pid, In_channel.with_open_bin (Filename.concat alive pid) In_channel.input_all)
          | _ -> None)
        lines

let within t what answer =
  let* answer = Duration.timeout patience ~late:None (Lwt.map Option.some answer) in
  match answer with Some answer -> Lwt.return answer | None -> failed t ("no answer to " ^ what)

let asked t what ?host request =
  let home = Node.Home.at t.home in
  within t what
    (let* started = Node.Daemon.start home ~executable:t.executable in
     match started with Ok _ -> Node.Client.request ~socket:(Node.Home.socket home) ?host request | Error error -> Lwt.return_error error)

let cleaned t =
  List.iter (fun (pid, _) -> try Unix.kill pid Sys.sigkill with Unix.Unix_error _ -> ()) (living t);
  match Sys.getenv_opt "KEEP" with Some _ -> () | None -> ignore (Sys.command ("rm -rf " ^ Filename.quote t.scratch))
