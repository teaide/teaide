open Lwt.Syntax

type recipient = Browser_itself | Tab of string
type error = No_browser | Exited of string | Said of string

type t = {
  process : Lwt_process.process;
  pending : (int, (Yojson.Safe.t, error) result Lwt.u) Hashtbl.t;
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
      let rec loop () =
        let* chunk = Lwt.catch (fun () -> Lwt_io.read ~count:65536 process#stdout) (fun _ -> Lwt.return "") in
        match chunk with
        | "" ->
            t.state <- `Stopped;
            Hashtbl.iter (fun name answered -> Lwt.wakeup_later answered (Error (Exited (string_of_int name)))) t.pending;
            Hashtbl.reset t.pending;
            Lwt.return_unit
        | chunk ->
            Buffer.add_string buffer chunk;
            let messages = String.split_on_char '\000' (Buffer.contents buffer) in
            let rest = List.nth messages (List.length messages - 1) in
            Buffer.clear buffer;
            Buffer.add_string buffer rest;
            List.iteri
              (fun at message ->
                match (at < List.length messages - 1, Yojson.Safe.from_string message) with
                | false, _ | (exception Yojson.Json_error _) -> ()
                | true, json -> (
                    let open Yojson.Safe.Util in
                    match (to_int_option (member "id" json), to_string_option (member "method" json)) with
                    | Some id, _ ->
                        Option.iter
                          (fun answered ->
                            Hashtbl.remove t.pending id;
                            Lwt.wakeup_later answered
                              (match member "error" json with
                              | `Null -> Ok (member "result" json)
                              | error -> Error (Said (Option.value ~default:(Yojson.Safe.to_string error) (to_string_option (member "message" error))))))
                          (Hashtbl.find_opt t.pending id)
                    | None, Some name -> (try heard ~session:(to_string_option (member "sessionId" json)) name (member "params" json) with _ -> ())
                    | None, None -> ()))
              messages;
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
        `Assoc
          ([ ("id", `Int id); ("method", `String name); ("params", params) ] @ match recipient with Browser_itself -> [] | Tab session -> [ ("sessionId", `String session) ])
      in
      Lwt.catch
        (fun () ->
          let* () = Lwt_io.write t.process#stdin (Yojson.Safe.to_string message ^ "\000") in
          let* () = Lwt_io.flush t.process#stdin in
          Lwt.pick [ answer; Lwt.map (fun () -> Error (Said (name ^ " got no answer in 30 s"))) (Lwt_unix.sleep 30.) ])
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
