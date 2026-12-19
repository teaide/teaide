open Lwt.Syntax

type recipient = Browser_itself | Tab of string
type error = No_browser | Exited of string | Said of string

type t = {
  process : Lwt_process.process;
  pending : (int, (Derived.Foreign.t, error) result Lwt.u) Hashtbl.t;
  mutable next : int;
  mutable state : [ `Running | `Stopped ];
}

let chrome () =
  match Sys.getenv_opt "TEAIDE_CHROME" with
  | Some path when path <> "" -> Some path
  | Some _ | None ->
      List.find_map
        (fun candidate ->
          match Filename.is_relative candidate with
          | false -> if Sys.file_exists candidate then Some candidate else None
          | true ->
              List.find_map
                (fun folder ->
                  let path = Filename.concat folder candidate in
                  if Sys.file_exists path then Some path else None)
                (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))))
        [
          "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
          "/Applications/Chromium.app/Contents/MacOS/Chromium";
          "google-chrome";
          "google-chrome-stable";
          "chromium";
          "chromium-browser";
        ]

let start ~profile ~heard =
  Option.fold ~none:(Error No_browser)
    ~some:(fun chrome ->
      let process =
        Lwt_process.open_process ~stderr:`Dev_null
          ( "/bin/sh",
            [|
              "sh";
              "-c";
              "exec \"$0\" \"$@\" 3<&0 4>&1 0</dev/null 1>/dev/null";
              chrome;
              "--headless=new";
              "--remote-debugging-pipe";
              "--no-first-run";
              "--no-default-browser-check";
              "--disable-extensions";
              "--disable-background-networking";
              "--disable-sync";
              "--disable-component-update";
              "--metrics-recording-only";
              "--mute-audio";
              "--hide-scrollbars";
              "--user-data-dir=" ^ profile;
              "about:blank";
            |] )
      in
      let t = { process; pending = Hashtbl.create 16; next = 1; state = `Running } in
      let buffer = Buffer.create 65536 in
      let told message =
        match Derived.parsed Devtools.message_of_json message with
        | Error (`Derived _) -> ()
        | Ok { id = Some id; error; result; _ } ->
            Option.iter
              (fun answered ->
                Hashtbl.remove t.pending id;
                Lwt.wakeup_later answered
                  (Option.fold ~none:(Ok (Option.value ~default:(Derived.Foreign.Foreign `Null) result))
                     ~some:(fun (Derived.Foreign.Foreign said as error) ->
                       Error
                         (Said
                            (Option.value ~default:(Yojson.Basic.to_string said)
                               (Option.bind (Result.to_option (Derived.Foreign.read Devtools.said_of_json error)) (fun ({ message } : Devtools.said) -> message)))))
                     error))
              (Hashtbl.find_opt t.pending id)
        | Ok { id = None; method_ = Some name; session_id; params; _ } -> (
            try heard ~session:session_id name (Option.value ~default:(Derived.Foreign.Foreign `Null) params) with _ -> ())
        | Ok { id = None; method_ = None; _ } -> ()
      in
      let rec taken chunk from =
        match String.index_from_opt chunk from '\000' with
        | None -> Buffer.add_substring buffer chunk from (String.length chunk - from)
        | Some at ->
            Buffer.add_substring buffer chunk from (at - from);
            let message = Buffer.contents buffer in
            Buffer.clear buffer;
            told message;
            taken chunk (at + 1)
      in
      let rec loop () =
        let* chunk = Lwt.catch (fun () -> Lwt_io.read ~count:65536 process#stdout) (fun _ -> Lwt.return "") in
        match chunk with
        | "" ->
            t.state <- `Stopped;
            Hashtbl.iter (fun name answered -> Lwt.wakeup_later answered (Error (Exited (string_of_int name)))) t.pending;
            Hashtbl.reset t.pending;
            Lwt.return_unit
        | chunk ->
            taken chunk 0;
            loop ()
      in
      Lwt.async loop;
      Ok t)
    (chrome ())

let send t recipient name params =
  match t.state with
  | `Stopped -> Lwt.return_error (Exited name)
  | `Running ->
      let id = t.next in
      t.next <- t.next + 1;
      let answer, answered = Lwt.wait () in
      Hashtbl.replace t.pending id answered;
      let message =
        Devtools.asking_to_json { id; method_ = name; params = Derived.Foreign.taken params; session_id = (match recipient with Browser_itself -> None | Tab session -> Some session) }
      in
      Lwt.catch
        (fun () ->
          let* () = Lwt_io.write t.process#stdin (Yojson.Basic.to_string message ^ "\000") in
          let* () = Lwt_io.flush t.process#stdin in
          let patience = Duration.of_seconds 30. in
          Duration.timeout patience ~late:(Error (Said (name ^ " got no answer in " ^ Duration.said patience))) answer)
        (fun _ ->
          Hashtbl.remove t.pending id;
          Lwt.return_error (Exited name))

let running t = t.state

let stop t =
  t.state <- `Stopped;
  (try t.process#terminate with Unix.Unix_error _ -> ());
  Lwt.map ignore (Lwt.pick [ Lwt.map ignore t.process#close; Lwt_unix.sleep 2. ])

let explained = function
  | No_browser -> "TeaIDE found no Chrome or Chromium on this computer (set TEAIDE_CHROME to its program)"
  | Exited asked -> "the browser stopped while it was asked " ^ asked
  | Said report -> report
