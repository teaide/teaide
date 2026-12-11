open Protocol

(** An endpoint that answers OpenAI's [audio/transcriptions]. *)
type cloud = { base_url : string; model : string; key : string option }

(** Where the person's dictation goes: a cloud endpoint they chose, or this machine. *)
type choice = Cloud of cloud | On_device

(** whisper.cpp on this machine: the program and the model it loads. *)
type whisper = { program : string; model : string }

(** NVIDIA Parakeet TDT as sherpa-onnx-offline loads it. *)
type parakeet = { program : string; tokens : string; encoder : string; decoder : string; joiner : string }

(** The recogniser on this machine: Parakeet, whisper-server kept warm, or whisper-cli once per clip. *)
type engine = Parakeet of parakeet | Served of whisper | Per_clip of whisper

(** The warm whisper-server: its port, and whether its model has loaded. *)
type warm = { whisper : whisper; port : int; process : Lwt_process.process_none; ready : (unit, string) result Lwt.t }

(** A take being dictated: its 16 kHz PCM by chunk number, the bytes the last partial text covered, and the transcription running. *)
type take = { pieces : (int, string) Hashtbl.t; mutable covered : int; mutable running : unit Lwt.t }

let nonempty value = match String.trim value with "" -> None | trimmed -> Some trimmed
let variable name = Option.bind (Sys.getenv_opt name) nonempty
let file name = Filename.concat (Trust.config ()) name
let server = ref None
let takes : (string, take) Hashtbl.t = Hashtbl.create 4
let () = at_exit (fun () -> Option.iter (fun warm -> warm.process#terminate) !server)

let chosen () =
  let keyed base_url =
    match Option.bind (try Some (In_channel.with_open_bin (file "dictation-key") In_channel.input_all) with Sys_error _ -> None) nonempty with
    | Some key -> Some key
    | None ->
        List.find_map
          (fun (name, base) -> if base = base_url then variable name else None)
          [ ("GROQ_API_KEY", "https://api.groq.com/openai/v1"); ("OPENAI_API_KEY", "https://api.openai.com/v1") ]
  in
  match Yojson.Safe.from_file (file "dictation.json") with
  | `Assoc fields -> (
      let text name = match List.assoc_opt name fields with Some (`String value) -> nonempty value | _ -> None in
      match (text "provider", text "base_url", text "model") with
      | Some "cloud", Some base_url, Some model -> Cloud { base_url; model; key = keyed base_url }
      | _ -> On_device)
  | _ -> On_device
  | exception (Sys_error _ | Yojson.Json_error _) -> On_device

let settings () =
  match chosen () with
  | Cloud { base_url; model; key } -> Dictation_cloud { base_url; model; key = Option.fold ~none:Key_required ~some:(fun _ -> Key_available) key }
  | On_device -> Dictation_on_device

let configure ~base_url ~model ~key =
  let write name content =
    let path = file name in
    let rec make dir =
      match Unix.mkdir dir 0o700 with
      | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
      | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
          make (Filename.dirname dir);
          make dir
    in
    try
      make (Filename.dirname path);
      let temporary, channel = Filename.open_temp_file ~perms:0o600 ~temp_dir:(Filename.dirname path) ".dictation-" ".part" in
      Fun.protect ~finally:(fun () -> close_out_noerr channel) (fun () -> output_string channel content);
      Sys.rename temporary path;
      Ok ()
    with Sys_error reason | Unix.Unix_error (_, _, reason) -> Error reason
  in
  let stored json = write "dictation.json" (Yojson.Safe.pretty_to_string json ^ "\n") in
  match (nonempty base_url, nonempty model) with
  | None, _ -> stored (`Assoc [ ("provider", `String "device") ])
  | Some _, None -> Error "Name the transcription model, such as whisper-large-v3-turbo."
  | Some base_url, Some _ when not (List.exists (fun scheme -> String.starts_with ~prefix:scheme base_url) [ "http://"; "https://" ]) ->
      Error "Enter the endpoint's base URL, starting with http:// or https://."
  | Some base_url, Some model ->
      Result.bind
        (Option.fold ~none:(Ok ()) ~some:(write "dictation-key") (Option.bind key nonempty))
        (fun () -> stored (`Assoc [ ("provider", `String "cloud"); ("base_url", `String base_url); ("model", `String model) ]))

let engine () =
  let executable path = match Unix.access path [ X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None in
  let located name =
    List.find_map
      (fun dir -> executable (Filename.concat dir name))
      (List.filter (( <> ) "") (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")) @ [ "/opt/homebrew/bin"; "/usr/local/bin" ]))
  in
  let home = Option.value ~default:"." (Sys.getenv_opt "HOME") in
  let sherpa = Option.fold ~none:(located "sherpa-onnx-offline") ~some:executable (variable "TEAIDE_SHERPA") in
  let parakeet =
    Option.bind sherpa (fun program ->
        let named = "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8" in
        List.find_map
          (fun dir ->
            let part name = List.find_opt Sys.file_exists [ Filename.concat dir (name ^ ".int8.onnx"); Filename.concat dir (name ^ ".onnx") ] in
            match (List.find_opt Sys.file_exists [ Filename.concat dir "tokens.txt" ], part "encoder", part "decoder", part "joiner") with
            | Some tokens, Some encoder, Some decoder, Some joiner -> Some (Parakeet { program; tokens; encoder; decoder; joiner })
            | _ -> None)
          (Option.fold
             ~none:[ List.fold_left Filename.concat home [ ".cache"; "sherpa-onnx"; named ]; Filename.concat (file "parakeet") named ]
             ~some:(fun dir -> [ dir ])
             (variable "TEAIDE_PARAKEET")))
  in
  let whisper =
    match variable "TEAIDE_WHISPER" with
    | Some path -> Option.map (fun program model -> Per_clip { program; model }) (executable path)
    | None -> (
        match located "whisper-server" with
        | Some program -> Some (fun model -> Served { program; model })
        | None -> Option.map (fun program model -> Per_clip { program; model }) (located "whisper-cli"))
  in
  let ggml () =
    match variable "TEAIDE_WHISPER_MODEL" with
    | Some path -> List.find_opt Sys.file_exists [ path ]
    | None ->
        let cache = List.fold_left Filename.concat home [ ".cache"; "whisper" ] in
        let listed dir =
          List.map (Filename.concat dir)
            (List.sort compare
               (List.filter
                  (fun name -> String.starts_with ~prefix:"ggml-" name && Filename.check_suffix name ".bin")
                  (try Array.to_list (Sys.readdir dir) with Sys_error _ -> [])))
        in
        List.find_opt Sys.file_exists ((Filename.concat cache "ggml-large-v3-turbo-q5_0.bin" :: listed cache) @ listed (file "whisper"))
  in
  match (parakeet, Option.bind whisper (fun built -> Option.map built (ggml ()))) with
  | Some found, _ | None, Some found -> Ok found
  | None, None -> ( match (sherpa, whisper) with None, None -> Error Missing_program | _ -> Error Missing_model)

let offer () =
  match chosen () with
  | Cloud _ -> Offer_cloud
  | On_device -> Result.fold ~ok:(fun _ -> Offer_on_device) ~error:(fun missing -> Offer_nothing { missing }) (engine ())

let transcribe pcm =
  let wav =
    let header = Bytes.create 44 in
    let text at words = Bytes.blit_string words 0 header at 4 in
    text 0 "RIFF";
    Bytes.set_int32_le header 4 (Int32.of_int (36 + String.length pcm));
    text 8 "WAVE";
    text 12 "fmt ";
    Bytes.set_int32_le header 16 16l;
    Bytes.set_int16_le header 20 1;
    Bytes.set_int16_le header 22 1;
    Bytes.set_int32_le header 24 16000l;
    Bytes.set_int32_le header 28 32000l;
    Bytes.set_int16_le header 32 2;
    Bytes.set_int16_le header 34 16;
    text 36 "data";
    Bytes.set_int32_le header 40 (Int32.of_int (String.length pcm));
    Bytes.to_string header ^ pcm
  in
  let clip wav =
    let path = Filename.temp_file "teaide-dictation-" ".wav" in
    Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel wav);
    path
  in
  let spoken text =
    String.concat " "
      (List.filter
         (fun line -> line <> "" && not (String.starts_with ~prefix:"[" line && String.ends_with ~suffix:"]" line))
         (List.map String.trim (String.split_on_char '\n' text)))
  in
  let asked ~url ~headers ~fields wav =
    Lwt_preemptive.detach
      (fun () ->
        let curl = Curl.init () in
        Fun.protect
          ~finally:(fun () -> Curl.cleanup curl)
          (fun () ->
            let body = Buffer.create 256 in
            Curl.set_url curl url;
            Curl.set_timeout curl 120;
            Curl.set_httpheader curl headers;
            Curl.set_httppost curl
              (Curl.CURLFORM_BUFFER ("file", "clip.wav", wav, Curl.CONTENTTYPE "audio/wav")
              :: List.map (fun (name, value) -> Curl.CURLFORM_CONTENT (name, value, Curl.DEFAULT)) (("response_format", "json") :: fields));
            Curl.set_writefunction curl (fun chunk ->
                Buffer.add_string body chunk;
                String.length chunk);
            match Curl.perform curl with
            | exception Curl.CurlException (_, _, report) -> Error (Dictation_failed { report })
            | () -> (
                let answer = Buffer.contents body in
                let text =
                  match Yojson.Safe.from_string answer with
                  | `Assoc fields -> ( match List.assoc_opt "text" fields with Some (`String text) -> Some text | _ -> None)
                  | _ -> None
                  | exception Yojson.Json_error _ -> None
                in
                match (Curl.get_responsecode curl, text) with
                | 200, Some text -> Ok (spoken text)
                | code, _ -> Error (Dictation_failed { report = Printf.sprintf "HTTP %d: %s" code (String.sub answer 0 (min 300 (String.length answer))) }))))
      ()
  in
  let served (whisper : whisper) wav =
    let started () =
      Option.iter (fun old -> old.process#terminate) !server;
      let port =
        let socket = Unix.socket PF_INET SOCK_STREAM 0 in
        Fun.protect
          ~finally:(fun () -> Unix.close socket)
          (fun () ->
            Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
            match Unix.getsockname socket with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 8080)
      in
      let process =
        Lwt_process.open_process_none ~stdout:`Dev_null ~stderr:`Dev_null
          (whisper.program, [| whisper.program; "-m"; whisper.model; "--host"; "127.0.0.1"; "--port"; string_of_int port; "-l"; "auto" |])
      in
      let rec loaded tries =
        match process#state with
        | Lwt_process.Exited _ -> Lwt.return (Error "whisper-server stopped while loading its model.")
        | Running when tries = 0 -> Lwt.return (Error "whisper-server did not load its model in time.")
        | Running ->
            Lwt.bind
              (Lwt_preemptive.detach
                 (fun () ->
                   let curl = Curl.init () in
                   Fun.protect
                     ~finally:(fun () -> Curl.cleanup curl)
                     (fun () ->
                       Curl.set_url curl (Printf.sprintf "http://127.0.0.1:%d/health" port);
                       Curl.set_timeout curl 2;
                       Curl.set_writefunction curl String.length;
                       match Curl.perform curl with () -> Curl.get_responsecode curl | exception Curl.CurlException _ -> 0))
                 ())
              (function 200 -> Lwt.return (Ok ()) | _ -> Lwt.bind (Lwt_unix.sleep 0.25) (fun () -> loaded (tries - 1)))
      in
      let warm = { whisper; port; process; ready = loaded 480 } in
      server := Some warm;
      warm
    in
    let warm =
      match !server with
      | Some warm when warm.whisper = whisper -> ( match warm.process#state with Running -> warm | Exited _ -> started ())
      | Some _ | None -> started ()
    in
    Lwt.bind warm.ready (function
      | Error report -> Lwt.return (Error (Dictation_failed { report }))
      | Ok () -> asked ~url:(Printf.sprintf "http://127.0.0.1:%d/inference" warm.port) ~headers:[] ~fields:[ ("temperature", "0.0") ] wav)
  in
  let per_clip (whisper : whisper) wav =
    let path = clip wav in
    Lwt.finalize
      (fun () ->
        Lwt_process.with_process_full ~timeout:300.
          (whisper.program, [| whisper.program; "-m"; whisper.model; "-l"; "auto"; "-nt"; "-np"; "-f"; path |])
          (fun process ->
            Lwt.bind (Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr)) (fun (out, err) ->
                Lwt.map
                  (function
                    | Unix.WEXITED 0 -> Ok (spoken out)
                    | Unix.WEXITED _ | WSIGNALED _ | WSTOPPED _ ->
                        Error (Dictation_failed { report = Option.value ~default:"whisper-cli failed." (List.find_opt (( <> ) "") (List.rev_map String.trim (String.split_on_char '\n' err))) }))
                  process#status)))
      (fun () ->
        (try Sys.remove path with Sys_error _ -> ());
        Lwt.return_unit)
  in
  let parakeet (found : parakeet) wav =
    let path = clip wav in
    Lwt.finalize
      (fun () ->
        Lwt_process.with_process_full ~timeout:120.
          ( found.program,
            [|
              found.program;
              "--tokens=" ^ found.tokens;
              "--encoder=" ^ found.encoder;
              "--decoder=" ^ found.decoder;
              "--joiner=" ^ found.joiner;
              "--model-type=nemo_transducer";
              "--num-threads=4";
              path;
            |] )
          (fun process ->
            Lwt.bind (Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr)) (fun (out, err) ->
                let lines = List.rev_map String.trim (String.split_on_char '\n' (out ^ "\n" ^ err)) in
                Lwt.map
                  (fun _ ->
                    Option.to_result
                      ~none:(Dictation_failed { report = Option.value ~default:"sherpa-onnx-offline printed no text." (List.find_opt (( <> ) "") lines) })
                      (List.find_map
                         (fun line ->
                           match Yojson.Safe.from_string line with
                           | `Assoc fields -> ( match List.assoc_opt "text" fields with Some (`String text) -> Some (spoken text) | _ -> None)
                           | _ -> None
                           | exception Yojson.Json_error _ -> None)
                         lines))
                  process#status)))
      (fun () ->
        (try Sys.remove path with Sys_error _ -> ());
        Lwt.return_unit)
  in
  if String.length pcm < 3200 then Lwt.return (Ok "")
  else
      Lwt.catch
        (fun () ->
          match chosen () with
          | Cloud { base_url; model; key } ->
              asked
                ~url:((if String.ends_with ~suffix:"/" base_url then String.sub base_url 0 (String.length base_url - 1) else base_url) ^ "/audio/transcriptions")
                ~headers:(Option.fold ~none:[] ~some:(fun key -> [ "Authorization: Bearer " ^ key ]) key)
                ~fields:[ ("model", model) ]
                wav
          | On_device -> (
              match engine () with
              | Error missing -> Lwt.return (Error (Dictation_unavailable { missing }))
              | Ok (Parakeet found) -> parakeet found wav
              | Ok (Served whisper) -> served whisper wav
              | Ok (Per_clip whisper) -> per_clip whisper wav))
        (fun failure -> Lwt.return (Error (Dictation_failed { report = Printexc.to_string failure })))

let listen ~take:name step ~answer =
  let assembled take upto = String.concat "" (List.filter_map (Hashtbl.find_opt take.pieces) (List.init upto Fun.id)) in
  let heard stage audio =
    Lwt.catch
      (fun () -> Lwt.bind (transcribe audio) (fun result -> answer (Result.map (fun text -> (text, stage)) result)))
      (fun _ -> Lwt.return_unit)
  in
  match (step, Hashtbl.find_opt takes name) with
  | Take_start, _ ->
      Hashtbl.replace takes name { pieces = Hashtbl.create 64; covered = 0; running = Lwt.return_unit };
      Lwt.return_unit
  | Take_cancel, _ ->
      Hashtbl.remove takes name;
      Lwt.return_unit
  | (Take_chunk _ | Take_finish _), None -> Lwt.return_unit
  | Take_chunk { number; pcm }, Some take -> (
      match Base64.decode pcm with
      | Error (`Msg report) -> answer (Error (Dictation_failed { report }))
      | Ok bytes ->
          Hashtbl.replace take.pieces number bytes;
          let audio = assembled take (Hashtbl.length take.pieces) in
          (match Lwt.state take.running with
          | (Return () | Fail _) when String.length audio - take.covered >= 48000 && String.length audio <= 960000 ->
              take.covered <- String.length audio;
              take.running <- heard Dictation_partial audio
          | Return () | Fail _ | Sleep -> ());
          Lwt.return_unit)
  | Take_finish { chunks }, Some take ->
      Hashtbl.remove takes name;
      Lwt.bind take.running (fun () -> heard Dictation_whole (assembled take chunks))
