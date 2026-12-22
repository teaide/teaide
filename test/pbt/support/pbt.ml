let count default = default * Option.fold ~none:1 ~some:(max 1) (Option.bind (Sys.getenv_opt "PBT_COUNT") int_of_string_opt)

let run tests =
  let seed =
    Option.value
      (Option.bind (Sys.getenv_opt "PBT_SEED") int_of_string_opt)
      ~default:(Random.State.bits (Random.State.make_self_init ()))
  in
  Printf.printf "PBT_SEED=%d\n%!" seed;
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let stopped over =
    Printf.eprintf "stopped: this test went over %s; run it again with PBT_SEED=%d\n%!" over seed;
    Unix._exit 1
  in
  let megabytes = 2048 and seconds = count 300 in
  ignore
    (Gc.create_alarm (fun () ->
         match (Gc.quick_stat ()).heap_words / (1024 * 1024 / (Sys.word_size / 8)) > megabytes with
         | true -> stopped (Printf.sprintf "%d MB" megabytes)
         | false -> ()));
  Sys.set_signal Sys.sigalrm (Signal_handle (fun _ -> stopped (Printf.sprintf "%d s" seconds)));
  ignore (Unix.setitimer ITIMER_REAL { it_interval = 0.; it_value = float_of_int seconds });
  exit (QCheck_base_runner.run_tests ~colors:false ~verbose:false ~rand:(Random.State.make [| seed |]) tests)

let utf8 =
  let open QCheck2.Gen in
  let piece =
    oneof_weighted
      [
        (6, map (String.make 1) (char_range 'a' 'e'));
        (2, oneof_list [ " "; "\n"; "\r\n"; "\r"; "\t"; "\""; "\\"; "/" ]);
        (2, oneof_list [ "é"; "ж"; "€"; "中"; "\u{FEFF}"; "\u{2028}" ]);
        (2, oneof_list [ "😀"; "𝄞"; "👩‍💻"; "\u{10FFFF}" ]);
        (1, oneof_list [ "\000"; "\x7f"; "\x1b" ]);
      ]
  in
  map (String.concat "") (list_size (oneof_weighted [ (4, int_range 0 8); (1, int_range 0 60) ]) piece)

let key = QCheck2.Gen.(oneof_weighted [ (5, oneof_list [ "a"; "b"; "c"; "tag"; "value" ]); (1, utf8) ])

let json =
  let open QCheck2.Gen in
  let scalar =
    oneof
      [
        pure `Null;
        map (fun truth -> `Bool truth) bool;
        map (fun number -> `Int number) (oneof [ int_small; int ]);
        map (fun number -> `Float number) (oneof [ float_range (-1e6) 1e6; oneof_list [ 0.1; -0.0; 1e300; 5e-324 ] ]);
        map (fun text -> `String text) utf8;
      ]
  in
  sized_size (int_range 0 6)
    (fix (fun self depth ->
         match depth with
         | 0 -> scalar
         | _ ->
             oneof_weighted
               [
                 (2, scalar);
                 (1, map (fun items -> `List items) (list_size (int_range 0 5) (self (depth - 1))));
                 (1, map (fun members -> `Assoc members) (list_size (int_range 0 5) (pair key (self (depth - 1)))));
               ]))

let development () = match Build.current with Development development -> development | Release -> failwith "the property tests run in a development build"

let temp_dir =
  let made = ref [] in
  let rec removed = function
    | [] -> ()
    | folders ->
        ignore (Sys.command (Filename.quote_command "rm" ("-rf" :: List.filteri (fun at _ -> at < 200) folders)));
        removed (List.filteri (fun at _ -> at >= 200) folders)
  in
  fun prefix ->
    let folder = Filename.temp_dir prefix "" in
    if !made = [] then (
      let owner = Unix.getpid () in
      at_exit (fun () -> if Unix.getpid () = owner then removed !made));
    made := folder :: !made;
    folder
