open QCheck2

let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "pbt-dictation-%d" (Unix.getpid ()))
let missing = Filename.concat scratch "missing"

let () =
  (try Unix.mkdir scratch 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
  List.iter (fun (name, value) -> Unix.putenv name value)
    [
      ("TEAIDE_CONFIG", Filename.concat scratch "config");
      ("GROQ_API_KEY", "");
      ("OPENAI_API_KEY", "");
      ("TEAIDE_WHISPER", missing);
      ("TEAIDE_WHISPER_MODEL", "");
      ("TEAIDE_SHERPA", missing);
      ("TEAIDE_PARAKEET", "");
    ]

let word = Gen.(string_size ~gen:(oneof_list [ 'a'; 'z'; '0'; '-'; '.'; '/'; ':'; '_' ]) (int_range 1 24))
let padding = Gen.oneof_list [ ""; " "; "\t"; "  \n" ]

let written path text =
  Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text);
  path

let () =
  let count = Pbt.count 200 in
  Pbt.run
    [
      Test.make ~name:"dictation: a saved cloud endpoint reads back trimmed, with its key known to be set or not" ~count
        Gen.(quad (oneof_list [ "http://"; "https://" ]) (triple padding word padding) (pair padding word) (option word))
        (fun (scheme, (lead, host, trail), (space, model), key) ->
          (try Sys.remove (Filename.concat (Filename.concat scratch "config") "dictation-key") with Sys_error _ -> ());
          Dictation.configure ~base_url:(lead ^ scheme ^ host ^ trail) ~model:(space ^ model ^ space) ~key = Ok ()
          && Dictation.settings ()
             = Protocol.Dictation_cloud
                 { base_url = scheme ^ host; model; key = Option.fold ~none:Protocol.Key_required ~some:(fun _ -> Protocol.Key_available) key }
          && Dictation.offer () = Protocol.Offer_cloud);
      Test.make ~name:"dictation: an empty base URL means on device, and a URL without a scheme is refused and changes nothing" ~count
        Gen.(pair padding word)
        (fun (space, host) ->
          Dictation.configure ~base_url:space ~model:"m" ~key:None = Ok ()
          && Dictation.settings () = Protocol.Dictation_on_device
          && Result.is_error (Dictation.configure ~base_url:("ftp" ^ host) ~model:"m" ~key:None)
          && Dictation.settings () = Protocol.Dictation_on_device
          && Dictation.offer () = Protocol.Offer_nothing { missing = Protocol.Missing_program });
      Test.make ~name:"dictation: whisper.cpp's lines become one line of words, its markers left out" ~count:(Pbt.count 20)
        Gen.(list_size (int_range 0 6) (oneof [ map (fun word -> "[" ^ word ^ "]") word; map2 ( ^ ) padding word; return "" ]))
        (fun lines ->
          let said = written (Filename.concat scratch "said.txt") (String.concat "\n" lines) in
          let program = written (Filename.concat scratch "whisper-cli") (Printf.sprintf "#!/bin/sh\ncat %s\n" (Filename.quote said)) in
          Unix.chmod program 0o755;
          Unix.putenv "TEAIDE_WHISPER" program;
          Unix.putenv "TEAIDE_WHISPER_MODEL" (written (Filename.concat scratch "ggml-stub.bin") "stub");
          ignore (Dictation.configure ~base_url:"" ~model:"" ~key:None);
          let heard = Lwt_main.run (Dictation.transcribe (String.make 4000 '\000')) in
          Unix.putenv "TEAIDE_WHISPER" missing;
          heard
          = Ok
              (String.concat " "
                 (List.filter
                    (fun line -> line <> "" && not (String.starts_with ~prefix:"[" line && String.ends_with ~suffix:"]" line))
                    (List.map String.trim lines))));
      Test.make ~name:"dictation: a take's chunks, in any order, reach Parakeet as one WAV of all of them, and its words come back whole and last"
        ~count:(Pbt.count 20)
        Gen.(pair (list_size (int_range 1 8) (int_range 0 30000)) bool)
        (fun (sizes, reversed) ->
          let model = Filename.concat scratch "parakeet" in
          (try Unix.mkdir model 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
          List.iter (fun name -> ignore (written (Filename.concat model name) "stub")) [ "tokens.txt"; "encoder.int8.onnx"; "decoder.int8.onnx"; "joiner.int8.onnx" ];
          let program =
            written (Filename.concat scratch "sherpa-onnx-offline")
              {|#!/bin/sh
for last; do :; done
echo 'loading the model' >&2
printf '{"text": " %s "}\n' "$(wc -c < "$last" | tr -d ' ')"
|}
          in
          Unix.chmod program 0o755;
          Unix.putenv "TEAIDE_SHERPA" program;
          Unix.putenv "TEAIDE_PARAKEET" model;
          ignore (Dictation.configure ~base_url:"" ~model:"" ~key:None);
          let answers = ref [] in
          let answer heard =
            answers := heard :: !answers;
            Lwt.return_unit
          in
          let take = "take" and chunks = List.mapi (fun number size -> (number, String.make size 'a')) sizes in
          let offered = Dictation.offer () in
          Lwt_main.run
            (Lwt.bind (Dictation.listen ~take Protocol.Take_start ~answer) (fun () ->
                 Lwt.bind
                   (Lwt_list.iter_s
                      (fun (number, pcm) -> Dictation.listen ~take (Protocol.Take_chunk { number; pcm = Base64.encode_string pcm }) ~answer)
                      (if reversed then List.rev chunks else chunks))
                   (fun () -> Dictation.listen ~take (Protocol.Take_finish { chunks = List.length chunks }) ~answer)));
          Unix.putenv "TEAIDE_SHERPA" missing;
          let total = List.fold_left ( + ) 0 sizes in
          offered = Protocol.Offer_on_device
          && List.hd !answers = Ok ((if total < 3200 then "" else string_of_int (44 + total)), Protocol.Dictation_whole)
          && List.for_all (function Ok (_, Protocol.Dictation_partial) -> true | _ -> false) (List.tl !answers));
    ]
