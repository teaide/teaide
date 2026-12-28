(* A terminal's session over real programs: every byte comes through once and before the end is told, a program that
   does not read holds nobody up, and nothing it started stays behind. *)
open QCheck2

(** What a program does with what is typed. *)
type reading = Reads | Ignores

(** What a command leaves running when it ends. *)
type helper = Silent | Holding  (** It keeps the command's output open. *)

let size cols rows = Option.get (Size.make ~cols ~rows)

let started ?(cwd = Filename.get_temp_dir_name ()) device command =
  match Session.start ~id:"t" ~cwd ~env:[] device (size 80 24) (Session.Command command) with
  | Ok session -> session
  | Error _ -> Test.fail_report "the program did not start"

let within seconds work =
  let answer = Atomic.make None in
  ignore (Thread.create (fun () -> Atomic.set answer (Some (work ()))) ());
  let deadline = Unix.gettimeofday () +. seconds in
  let rec wait () =
    match Atomic.get answer with
    | Some _ as answered -> answered
    | None when Unix.gettimeofday () > deadline -> None
    | None ->
        Thread.delay 0.005;
        wait ()
  in
  wait ()

let ended session =
  match Session.settle session ~until:(Unix.gettimeofday () +. 10.) with
  | Session.Ended { code; _ } -> code
  | Session.Running | Session.Ending -> Test.fail_report "the program did not end"

let rec shown_ready session =
  if not (List.exists (String.starts_with ~prefix:"ready") (Session.screen session ~scrollback:0).lines) then (
    Thread.delay 0.01;
    shown_ready session)

let file text =
  let path = Filename.concat (Pbt.temp_dir "teaide-terminal") "said" in
  Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text);
  path

let () =
  Pbt.run
    [
      Test.make ~name:"the first bytes of a text are whole characters, as many as fit" ~count:(Pbt.count 1000) ~print:Print.(pair int string)
        Gen.(pair (int_range 0 20) (oneof [ Pbt.utf8; string_size (int_range 0 30) ]))
        (fun (bytes, text) ->
          let first = Utf8.first (Utf8.Size.bytes bytes) text in
          let lost = min bytes (String.length text) - String.length first in
          String.starts_with ~prefix:first text && lost >= 0 && lost <= 3
          && ((not (String.is_valid_utf_8 text)) || (String.is_valid_utf_8 first && (lost = 0 || String.length first + Uchar.utf_decode_length (String.get_utf_8_uchar text (String.length first)) > bytes))));
      Test.make ~name:"a watcher hears every byte a program wrote, then its end once, whenever it began to listen" ~count:(Pbt.count 30)
        ~print:Print.(triple int int float)
        Gen.(triple (int_range 0 400_000) (int_range 0 255) (oneof_list [ 0.; 0.01; 0.3 ]))
        (fun (length, code, late) ->
          let said = String.init length (fun at -> Char.chr (((at * 7) + (at / 251)) land 255)) in
          let session = started Session.Pipe (Printf.sprintf "cat %s; exit %d" (Filename.quote (file said)) code) in
          Thread.delay late;
          let lock = Mutex.create () and heard = Buffer.create length and ends = ref [] in
          ignore
            (Session.watch session (fun event ->
                 Mutex.protect lock (fun () ->
                     match (event, !ends) with
                     | Session.Output text, [] -> Buffer.add_string heard text
                     | Session.Output _, _ -> ends := -1 :: !ends
                     | Session.Exit code, _ -> ends := code :: !ends)));
          ignore (ended session);
          Mutex.protect lock (fun () ->
              (!ends = [ code ] || Test.fail_reportf "ends %s" (Print.(list int) !ends))
              && (String.equal (Buffer.contents heard) said || Test.fail_reportf "%d bytes of %d" (Buffer.length heard) length)));
      Test.make ~name:"typing into a program returns, a change of size and the end still work, whether it reads or not" ~count:(Pbt.count 10)
        ~print:(fun (reading, length) -> Printf.sprintf "%s %d" (match reading with Reads -> "reads" | Ignores -> "ignores") length)
        Gen.(pair (oneof_list [ Reads; Ignores ]) (oneof_list [ 10; 2_000; 100_000 ]))
        (fun (reading, length) ->
          let session = started Session.Terminal ("stty raw -echo; echo ready; " ^ match reading with Reads -> "cat > /dev/null" | Ignores -> "sleep 30") in
          shown_ready session;
          let typed = within 2. (fun () -> Session.write session (String.make length 'x')) in
          let resized = within 2. (fun () -> Session.resize session (size 100 40)) in
          let finished = within 6. (fun () -> Session.finish session ~signal:Sys.sigterm ~grace:1.) in
          let after = within 2. (fun () -> Session.write session "x") in
          (typed = Some (Ok ()) || Test.fail_report "typing did not return")
          && (resized = Some () || Test.fail_report "the size did not change")
          && (match finished with Some (Session.Ended _) -> true | Some _ | None -> Test.fail_report "it did not end")
          && match after with Some (Error (`Session Session.Not_running)) -> true | Some _ -> Test.fail_report "typed into an ended program" | None -> Test.fail_report "typing after the end did not return");
      Test.make ~name:"what is typed reaches the program whole and in order" ~count:(Pbt.count 10) ~print:Print.(list int)
        Gen.(list_size (int_range 1 6) (oneof [ int_range 1 20; int_range 1_000 30_000 ]))
        (fun lengths ->
          let typed = List.mapi (fun at length -> String.make length (Char.chr (97 + at))) lengths in
          let whole = String.concat "" typed in
          let kept = file "" in
          let session = started Session.Terminal (Printf.sprintf "stty raw -echo; echo ready; head -c %d > %s" (String.length whole) (Filename.quote kept)) in
          shown_ready session;
          List.iter (fun text -> ignore (Session.write session text)) typed;
          ignore (ended session);
          String.equal (In_channel.with_open_bin kept In_channel.input_all) whole || Test.fail_report "it was not what was typed");
      Test.make ~name:"a client's frames, cut anywhere, reach the program, and its answer comes back whole with its end last" ~count:(Pbt.count 20)
        ~print:Print.(triple (list string) (list int) int)
        Gen.(triple (list_size (int_range 1 5) (string_size (oneof [ int_range 1 20; int_range 1_000 20_000 ]))) (list_size (int_range 0 6) (int_range 0 20_000)) (int_range 0 100))
        (fun (typed, cuts, code) ->
          let whole = String.concat "" typed in
          let session =
            started Session.Terminal (Printf.sprintf "stty raw -echo; echo ready; head -c %d; stty size; exit %d" (String.length whole) code)
          in
          shown_ready session;
          match Stream.start ~find:(fun id -> if id = "t" then Some session else None) with
          | Error _ -> Test.fail_report "no stream"
          | Ok { port; key } ->
              let client = Unix.socket ~cloexec:true PF_INET SOCK_STREAM 0 in
              Unix.connect client (ADDR_INET (Unix.inet_addr_loopback, port));
              let frame kind payload =
                let head = Bytes.create 5 in
                Bytes.set head 0 kind;
                Bytes.set_int32_be head 1 (Int32.of_int (String.length payload));
                Bytes.to_string head ^ payload
              in
              let sent = key ^ " t\n" ^ frame 's' "61 17" ^ String.concat "" (List.map (frame 'i') typed) in
              let cuts = List.sort_uniq Int.compare (0 :: String.length sent :: List.filter (fun at -> at < String.length sent) cuts) in
              let rec parts = function from :: (till :: _ as rest) -> (from, till - from) :: parts rest | [ _ ] | [] -> [] in
              ignore (Thread.create (fun () -> List.iter (fun (from, length) -> ignore (Unix.write_substring client sent from length); Thread.delay 0.001) (parts cuts)) ());
              let input = Unix.in_channel_of_descr client in
              let rec received () =
                match really_input_string input 5 with
                | exception (End_of_file | Sys_error _) -> []
                | head ->
                    let payload = really_input_string input (Int32.to_int (String.get_int32_be head 1)) in
                    (head.[0], payload) :: received ()
              in
              let frames = received () in
              close_in_noerr input;
              let output = String.concat "" (List.filter_map (function 'o', text -> Some text | _ -> None) frames) in
              (fst (List.hd frames) = 'a' || Test.fail_report "it was not attached first")
              && (List.filter (function 'o', _ | 'a', _ -> false | _ -> true) frames = [ ('x', string_of_int code) ] && fst (List.nth frames (List.length frames - 1)) = 'x'
                 || Test.fail_report "its end is not told once, last")
              && (String.equal output ("ready\r\n" ^ whole ^ "17 61\n") || String.equal output ("ready\n" ^ whole ^ "17 61\n") || Test.fail_reportf "%d bytes for %d" (String.length output) (String.length whole)));
      Test.make ~name:"a client that types on after the program ended still hears its last bytes and its end" ~count:(Pbt.count 20) ~print:Print.int
        Gen.(int_range 1 900_000)
        (fun length ->
          let session = started Session.Terminal (Printf.sprintf "stty raw -echo; head -c %d /dev/zero | tr '\\0' x; exit 7" length) in
          ignore (ended session);
          match Stream.start ~find:(fun _ -> Some session) with
          | Error _ -> Test.fail_report "no stream"
          | Ok { port; key } ->
              let client = Unix.socket ~cloexec:true PF_INET SOCK_STREAM 0 in
              Unix.connect client (ADDR_INET (Unix.inet_addr_loopback, port));
              ignore (Unix.write_substring client (key ^ " t\n") 0 (String.length key + 3));
              let rec types () =
                match Unix.write_substring client "i\000\000\000\001x" 0 6 with
                | exception Unix.Unix_error _ -> ()
                | _ ->
                    Thread.delay 0.0001;
                    types ()
              in
              let typing = Thread.create types () in
              let input = Unix.in_channel_of_descr client in
              let rec received sum =
                match really_input_string input 5 with
                | exception (End_of_file | Sys_error _) -> (sum, None)
                | head -> (
                    Thread.delay 0.0002;
                    match (head.[0], really_input_string input (Int32.to_int (String.get_int32_be head 1))) with
                    | exception (End_of_file | Sys_error _) -> (sum, None)
                    | 'o', text -> received (sum + String.length text)
                    | 'x', code -> (sum, Some code)
                    | _ -> received sum)
              in
              let heard = received 0 in
              (try Unix.shutdown client SHUTDOWN_SEND with Unix.Unix_error _ -> ());
              Thread.join typing;
              close_in_noerr input;
              heard = (length, Some "7") || Test.fail_reportf "%d bytes of %d, %s" (fst heard) length (Option.fold ~none:"no end" ~some:(( ^ ) "ended with ") (snd heard)));
      Test.make ~name:"a process's log has each line's own end, however long the line or often it was drawn over" ~count:(Pbt.count 40)
        ~print:Print.(list (pair int string))
        Gen.(list_size (int_range 1 5) (pair (oneof [ int_range 0 5; int_range 200 3_000 ]) (string_size ~gen:(char_range 'a' 'z') (int_range 1 20))))
        (fun lines ->
          let said = String.concat "" (List.map (fun (redraws, last) -> String.concat "" (List.init redraws (Printf.sprintf "\r%d%% é")) ^ "\r" ^ last ^ "\n") lines) in
          let order = Result.get_ok (Terminal.Process.ordered ~name:"p" ~command:("cat " ^ Filename.quote (file said))) in
          match Terminal.Process.start ~root:(Filename.get_temp_dir_name ()) ~id:"p" Session.Pipe order with
          | Error _ -> Test.fail_report "the process did not start"
          | Ok process ->
              ignore (ended (Terminal.Process.session process));
              let got = Terminal.Process.tail process 100 in
              got = List.map snd lines || Test.fail_reportf "got %s" (Print.(list string) got));
      Test.make ~name:"a command answers when it ends, with its code and output, whatever it leaves running" ~count:(Pbt.count 10)
        ~print:(fun (helper, code, said) -> Printf.sprintf "%s %d %S" (match helper with Some Silent -> "silent" | Some Holding -> "holding" | None -> "none") code said)
        Gen.(triple (oneof_list [ None; Some Silent; Some Holding ]) (int_range 0 100) (string_size ~gen:(char_range 'a' 'z') (int_range 0 200_000)))
        (fun (helper, code, said) ->
          let left = match helper with None -> "" | Some Silent -> "sleep 5 > /dev/null 2>&1 & " | Some Holding -> "sleep 5 & " in
          let folder = Filename.get_temp_dir_name () in
          match within 3. (fun () -> Terminal.execute folder ~folder ~seconds:4 (Printf.sprintf "%scat %s; exit %d" left (Filename.quote (file said)) code)) with
          | None -> Test.fail_report "it waits for what the command left running"
          | Some ran ->
              (ran.exit_code = code && ran.timed_out = None || Test.fail_reportf "exit %d" ran.exit_code)
              && (String.equal ran.output said || Test.fail_reportf "%d bytes of %d" (String.length ran.output) (String.length said)));
      Test.make ~name:"output cut to its first bytes ends on a whole character" ~count:(Pbt.count 6) ~print:Print.(pair int string)
        Gen.(pair (int_range 0 3) (oneof_list [ "é"; "中"; "😀" ]))
        (fun (shift, character) ->
          let said = String.make shift 'a' ^ String.concat "" (List.init 110_000 (fun _ -> character)) in
          let folder = Filename.get_temp_dir_name () in
          let ran = Terminal.execute folder ~folder ~seconds:20 ("cat " ^ Filename.quote (file said)) in
          (String.starts_with ~prefix:ran.output said || Test.fail_report "it shows a character the command never wrote")
          && (Option.fold ~none:false ~some:(fun (cut : Terminal.truncated) -> cut.shown_bytes = String.length ran.output && cut.total_bytes = String.length said) ran.truncated
             || Test.fail_report "the cut is not told as it was"));
      Test.make ~name:"a session counts the programs beside its first, and looking at it costs next to nothing" ~count:(Pbt.count 6) ~print:Print.int (Gen.int_range 0 5)
        (fun helpers ->
          let session = started Session.Terminal (String.concat "" (List.init helpers (fun _ -> "sleep 30 & ")) ^ "echo ready; wait; read -r _") in
          Fun.protect
            ~finally:(fun () -> ignore (Session.finish session ~signal:Sys.sighup ~grace:0.5))
            (fun () ->
              shown_ready session;
              let before = Sys.time () in
              let counts = List.init 20 (fun _ -> (Session.view session).programs) in
              let spent = Sys.time () -. before in
              (List.for_all (( = ) helpers) counts || Test.fail_reportf "it counts %s" (Print.(list int) counts))
              && (spent < 1. || Test.fail_reportf "20 looks take %.1f s of the processor" spent)));
      Test.make ~name:"nothing a session started stays behind once it is finished" ~count:(Pbt.count 6) ~print:Print.(pair int string)
        Gen.(pair (int_range 0 3) (oneof_list [ ""; "trap '' HUP TERM; "; "set -m; " ]))
        (fun (helpers, manner) ->
          let session =
            started Session.Terminal (manner ^ String.concat "" (List.init helpers (fun _ -> "sh -c 'sleep 30; :' & ")) ^ "echo ready; sleep 30; :")
          in
          shown_ready session;
          ignore (Session.finish session ~signal:Sys.sighup ~grace:0.5);
          let deadline = Unix.gettimeofday () +. 5. in
          let rec gone () =
            match (Session.view session).programs with
            | 0 when (match Unix.kill (Session.view session).pid 0 with () -> false | exception Unix.Unix_error _ -> true) -> true
            | left when Unix.gettimeofday () > deadline -> Test.fail_reportf "%d are left" left
            | _ ->
                Thread.delay 0.05;
                gone ()
          in
          gone ());
    ]
