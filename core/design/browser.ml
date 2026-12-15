open Lwt.Syntax

type error = No_browser | Exited of string | Timed_out of string | Refused of string
type source = Address of string | Served of { path : string; read : string -> string option Lwt.t }
type look = Picture | Measured
type capture = { viewport : Shot.Viewport.t; png : string; measured : Yojson.Safe.t option; styles : Yojson.Safe.t; blocked : string list }
type clip = { x : float; y : float; width : float; height : float; scale : float }

(** Whom a DevTools command is for: the browser, or one attached tab. *)
type recipient = Browser_itself | Tab of string

(** One running Chrome: the pipe to it, the commands waiting for their answers, and what the reader saw. *)
type connection = {
  output : Lwt_io.output_channel;
  pending : (int, (Derived.Foreign.t, [ `Closed | `Said of string ]) result Lwt.u) Hashtbl.t;
  next : int ref;
  loaded : unit Lwt_condition.t;
  blocked : string list ref;
  served : source;
}

(** A loaded tab of the running browser, and the connection it is reached through. *)
type tab = { connection : connection; recipient : recipient }

let send connection recipient name params =
  let id = !(connection.next) in
  incr connection.next;
  let answer, answered = Lwt.wait () in
  Hashtbl.replace connection.pending id answered;
  let message : Devtools.asking =
    { id; method_ = name; params = Foreign params; session_id = (match recipient with Browser_itself -> None | Tab session -> Some session) }
  in
  Lwt.catch
    (fun () ->
      let* () = Lwt_io.write connection.output (Yojson.Basic.to_string (Devtools.asking_to_json message) ^ "\000") in
      let* () = Lwt_io.flush connection.output in
      Lwt.map (Result.map_error (function `Closed -> `Browser (Exited name) | `Said report -> `Browser (Refused (name ^ ": " ^ report)))) answer)
    (function
      | Unix.Unix_error (Unix.EPIPE, _, _) | Lwt_io.Channel_closed _ ->
          Hashtbl.remove connection.pending id;
          Lwt.return_error (`Browser (Exited name))
      | other -> Lwt.reraise other)

let evaluate tab expression =
  Lwt.map
    (fun answer ->
      Result.bind answer (fun evaluated ->
          match Derived.Foreign.read Devtools.evaluated_of_json evaluated with
          | Ok { exception_details = Some thrown; _ } ->
              Error
                (`Browser
                  (Refused
                     ("Runtime.evaluate: "
                     ^ Option.value ~default:(Option.value ~default:"it threw" thrown.text) (Option.bind thrown.exception_ (fun (described : Devtools.described) -> described.description)))))
          | Ok { result; exception_details = None } ->
              Ok (Option.fold ~none:`Null ~some:Derived.Foreign.given (Option.bind result (fun (remote : Devtools.remote) -> remote.value)))
          | Error _ -> Ok `Null))
    (send tab.connection tab.recipient "Runtime.evaluate" (Devtools.evaluating_to_json { expression; await_promise = Some true; return_by_value = true }))

let screenshot tab clip =
  Lwt.map
    (fun answer ->
      Result.bind answer (fun shot ->
          Result.map_error
            (fun (`Msg report) -> `Browser (Refused ("Page.captureScreenshot: " ^ report)))
            (Base64.decode (Result.fold ~ok:(fun (shot : Devtools.shot) -> shot.data) ~error:(fun _ -> "") (Derived.Foreign.read Devtools.shot_of_json shot)))))
    (send tab.connection tab.recipient "Page.captureScreenshot"
       (Devtools.shooting_to_json
          {
            format = "png";
            quality = None;
            clip = Option.map (fun (clip : clip) : Devtools.clip -> { x = clip.x; y = clip.y; width = clip.width; height = clip.height; scale = clip.scale }) clip;
            capture_beyond_viewport = Option.map (fun _ -> true) clip;
          }))

let blocked tab = List.rev !(tab.connection.blocked)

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
                (fun folder -> let path = Filename.concat folder candidate in if Sys.file_exists path then Some path else None)
                (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))))
        [
          "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
          "/Applications/Chromium.app/Contents/MacOS/Chromium";
          "google-chrome";
          "google-chrome-stable";
          "chromium";
          "chromium-browser";
        ]

let visit source pages work =
  let origin = "http://files.teaide.invalid/" in
  match chrome () with
  | None -> Lwt.return_error (`Browser No_browser)
  | Some chrome ->
      let profile = Filename.temp_dir "teaide-chrome" "" in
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
              "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE 127.0.0.1";
              "--user-data-dir=" ^ profile;
              "about:blank";
            |] )
      in
      let connection =
        { output = process#stdin; pending = Hashtbl.create 16; next = ref 1; loaded = Lwt_condition.create (); blocked = ref []; served = source }
      in
      let read_from input connection =
        let intercepted connection session params =
          let paused = Result.to_option (Derived.Foreign.read Devtools.paused_of_json params) in
          let request_id = Option.value ~default:"" (Option.bind paused (fun (paused : Devtools.paused) -> paused.request_id))
          and url =
            Option.value ~default:""
              (Option.bind paused (fun (paused : Devtools.paused) -> Option.bind paused.request (fun (request : Devtools.request) -> request.url)))
          in
          let tab = Tab session in
          let refuse () =
            connection.blocked := List.filteri (fun at _ -> at < 20) (url :: !(connection.blocked));
            send connection tab "Fetch.failRequest" (Devtools.failing_to_json { request_id; error_reason = "BlockedByClient" })
          in
          let answered =
            match (connection.served, String.starts_with ~prefix:origin url, Target.reach url) with
            | Served { read; _ }, true, _ -> (
                let decoded =
                  let raw = List.hd (String.split_on_char '#' (List.hd (String.split_on_char '?' (String.sub url (String.length origin) (String.length url - String.length origin))))) in
                  let buffer = Buffer.create (String.length raw) in
                  let rec walk at =
                    match (at < String.length raw, at + 2 < String.length raw) with
                    | false, _ -> Buffer.contents buffer
                    | true, true when raw.[at] = '%' -> (
                        match int_of_string_opt ("0x" ^ String.sub raw (at + 1) 2) with
                        | Some code ->
                            Buffer.add_char buffer (Char.chr code);
                            walk (at + 3)
                        | None ->
                            Buffer.add_char buffer raw.[at];
                            walk (at + 1))
                    | true, _ ->
                        Buffer.add_char buffer raw.[at];
                        walk (at + 1)
                  in
                  walk 0
                in
                let kind =
                  Option.value ~default:"application/octet-stream"
                    (List.assoc_opt (String.lowercase_ascii (Filename.extension decoded))
                       [ (".html", "text/html; charset=utf-8"); (".htm", "text/html; charset=utf-8"); (".css", "text/css"); (".js", "text/javascript");
                         (".mjs", "text/javascript"); (".json", "application/json"); (".svg", "image/svg+xml"); (".png", "image/png"); (".jpg", "image/jpeg");
                         (".jpeg", "image/jpeg"); (".gif", "image/gif"); (".webp", "image/webp"); (".woff2", "font/woff2"); (".woff", "font/woff"); (".txt", "text/plain") ])
                in
                let* found = Option.fold ~none:(Lwt.return_none) ~some:(fun (_ : Target.t) -> read decoded) (Target.file decoded) in
                match found with
                | Some body ->
                    send connection tab "Fetch.fulfillRequest"
                      (Devtools.fulfilling_to_json
                         {
                           request_id;
                           response_code = 200;
                           response_headers =
                             Some
                               [
                                 { name = "Content-Type"; value = kind };
                                 { name = "Content-Security-Policy"; value = "default-src 'self' data: blob: 'unsafe-inline'" };
                               ];
                           body = Base64.encode_string body;
                         })
                | None -> send connection tab "Fetch.fulfillRequest" (Devtools.fulfilling_to_json { request_id; response_code = 404; response_headers = None; body = "" }))
            | Address _, _, Loopback -> send connection tab "Fetch.continueRequest" (Devtools.continuing_to_json { request_id })
            | _, _, (Loopback | Elsewhere) when String.starts_with ~prefix:"data:" url || String.starts_with ~prefix:"blob:" url ->
                send connection tab "Fetch.continueRequest" (Devtools.continuing_to_json { request_id })
            | _, _, (Loopback | Elsewhere) -> refuse ()
          in
          Lwt.map ignore answered
        in
        let buffer = Buffer.create 65536 in
        let rec loop () =
          let* chunk = Lwt.catch (fun () -> Lwt_io.read ~count:65536 input) (fun _ -> Lwt.return "") in
          match chunk with
          | "" ->
              Hashtbl.iter (fun _ answered -> Lwt.wakeup_later answered (Error `Closed)) connection.pending;
              Hashtbl.reset connection.pending;
              Lwt.return_unit
          | chunk ->
              Buffer.add_string buffer chunk;
              let text = Buffer.contents buffer in
              let messages = String.split_on_char '\000' text in
              let complete = List.filteri (fun at _ -> at < List.length messages - 1) messages in
              Buffer.clear buffer;
              Buffer.add_string buffer (List.nth messages (List.length messages - 1));
              List.iter
                (fun message ->
                  match Derived.parsed Devtools.message_of_json message with
                  | Error _ -> ()
                  | Ok ({ id = Some id; _ } as answer) ->
                      Option.iter
                        (fun answered ->
                          Hashtbl.remove connection.pending id;
                          Lwt.wakeup_later answered
                            (Option.fold
                               ~none:(Ok (Option.value ~default:(Derived.Foreign.Foreign `Null) answer.result))
                               ~some:(fun (Derived.Foreign.Foreign error as given) ->
                                 Error
                                   (`Said
                                     (Option.value ~default:(Yojson.Basic.to_string error)
                                        (Option.bind (Result.to_option (Derived.Foreign.read Devtools.said_of_json given)) (fun (said : Devtools.said) -> said.message)))))
                               (Option.bind answer.error (function Derived.Foreign.Foreign `Null -> None | error -> Some error))))
                        (Hashtbl.find_opt connection.pending id)
                  | Ok { id = None; method_ = Some "Fetch.requestPaused"; session_id; params; _ } ->
                      Lwt.async (fun () ->
                          Lwt.catch
                            (fun () -> intercepted connection (Option.value ~default:"" session_id) (Option.value ~default:(Derived.Foreign.Foreign `Null) params))
                            (fun _ -> Lwt.return_unit))
                  | Ok { id = None; method_ = Some "Page.loadEventFired"; _ } -> Lwt_condition.broadcast connection.loaded ()
                  | Ok { id = None; _ } -> ())
                complete;
              loop ()
        in
        loop ()
      in
      let reading = read_from process#stdout connection in
      let rec removed path =
        match Unix.lstat path with
        | exception Unix.Unix_error _ -> ()
        | { st_kind = S_DIR; _ } ->
            Array.iter (fun name -> removed (Filename.concat path name)) (try Sys.readdir path with Sys_error _ -> [||]);
            (try Unix.rmdir path with Unix.Unix_error _ -> ())
        | _ -> ( try Unix.unlink path with Unix.Unix_error _ -> ())
      in
      let address = match source with Address url -> url | Served { path; _ } -> origin ^ path in
      let quiet =
        "new Promise((settled) => { let timer = setTimeout(done, 600); const deadline = setTimeout(done, 8000); const watcher = new \
         MutationObserver(() => { clearTimeout(timer); timer = setTimeout(done, 600); }); watcher.observe(document, { subtree: true, childList: \
         true, attributes: true, characterData: true }); function done() { watcher.disconnect(); clearTimeout(timer); clearTimeout(deadline); \
         settled(true); } }).then(() => document.fonts ? Promise.race([document.fonts.ready, new Promise((later) => setTimeout(later, 2000))]) : true).then(() => true)"
      in
      let opened (viewport, scale) =
        let open Lwt_result.Syntax in
        let* created = send connection Browser_itself "Target.createTarget" (Devtools.creating_to_json { url = "about:blank" }) in
        let target = Result.fold ~ok:(fun (created : Devtools.created) -> created.target_id) ~error:(fun _ -> "") (Derived.Foreign.read Devtools.created_of_json created) in
        let closed () = Lwt.map ignore (send connection Browser_itself "Target.closeTarget" (Devtools.closing_to_json { target_id = target })) in
        Lwt.finalize
          (fun () ->
            let* attached = send connection Browser_itself "Target.attachToTarget" (Devtools.attaching_to_json { target_id = target; flatten = true }) in
            let tab =
              {
                connection;
                recipient = Tab (Result.fold ~ok:(fun (attached : Devtools.attached) -> attached.session_id) ~error:(fun _ -> "") (Derived.Foreign.read Devtools.attached_of_json attached));
              }
            in
            let* _ = send connection tab.recipient "Page.enable" (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed [])) in
            let* _ = send connection tab.recipient "Fetch.enable" (Devtools.fetching_to_json { patterns = [ { url_pattern = "*" } ] }) in
            let* _ =
              send connection tab.recipient "Emulation.setDeviceMetricsOverride"
                (Devtools.metrics_to_json { width = viewport.Shot.Viewport.width; height = viewport.height; device_scale_factor = scale; mobile = false })
            in
            let loaded = Lwt_condition.wait connection.loaded in
            let* navigated = send connection tab.recipient "Page.navigate" (Devtools.navigating_to_json { url = address }) in
            let* () =
              match Option.bind (Result.to_option (Derived.Foreign.read Devtools.gone_of_json navigated)) (fun (gone : Devtools.gone) -> gone.error_text) with
              | Some failure -> Lwt.return_error (`Browser (Refused ("Page.navigate: " ^ failure ^ " (" ^ address ^ ")")))
              | None -> Lwt.pick [ Lwt.map Result.ok loaded; Lwt.map (fun () -> Error (`Browser (Timed_out "the page's load event"))) (Lwt_unix.sleep 20.) ]
            in
            let* _ = evaluate tab quiet in
            work viewport tab)
          closed
      in
      let work =
        Lwt_list.fold_left_s
          (fun taken page ->
            match taken with
            | Error _ -> Lwt.return taken
            | Ok done_ ->
                connection.blocked := [];
                Lwt.map (Result.map (fun one -> done_ @ [ one ])) (opened page))
          (Ok []) pages
      in
      Lwt.finalize
        (fun () ->
          let* result = Lwt.pick [ work; Lwt.map (fun () -> Error (`Browser (Timed_out "the capture"))) (Lwt_unix.sleep 180.) ] in
          let* _ = Lwt.pick [ send connection Browser_itself "Browser.close" (Derived.Keyed.to_json Derived.Foreign.to_json (Keyed [])); Lwt.map (fun () -> Ok (Derived.Foreign.Foreign `Null)) (Lwt_unix.sleep 3.) ] in
          Lwt.return result)
        (fun () ->
          (try process#terminate with Unix.Unix_error _ -> ());
          let* _ = Lwt.pick [ Lwt.map ignore process#close; Lwt_unix.sleep 2. ] in
          Lwt.cancel reading;
          removed profile;
          Lwt.return_unit)

(** What a measured capture adds to the audit: each checker's findings, or why it could not run. *)
module Measured = struct
  open Jsonkit.Primitives

  type failed = { error : string } [@@deriving to_json]
  type checked = { axe : Derived.Foreign.t; ibm : Derived.Foreign.t; carbon : Derived.Foreign.t } [@@deriving to_json]
end

let capture source viewports look =
  let open Lwt_result.Syntax in
  let kept answer =
    Lwt.map
      (function
        | Ok value -> Derived.Foreign.taken value
        | Error (`Browser error) ->
            Derived.Foreign.Foreign
              (Measured.failed_to_json
                 { error = (match error with No_browser -> "no browser" | Exited asked -> "exited while " ^ asked | Timed_out waiting -> "timed out waiting for " ^ waiting | Refused report -> report) }))
      answer
  in
  visit source
    (List.map (fun viewport -> (viewport, 1)) viewports)
    (fun viewport tab ->
      let* measured =
        match look with
        | Picture -> Lwt.return_ok None
        | Measured ->
            let* audited = evaluate tab Scripts.audit in
            let* filed =
              evaluate tab
                (String.concat "\n"
                   [
                     "(() => {";
                     "if (!document.querySelector('.widget-alone')) return [];";
                     Str.global_replace (Str.regexp "^export const ") "const " Scripts.carbon_rules;
                     Str.global_replace (Str.regexp "^export const ") "const " Scripts.geometry_probe;
                     "const filed = Object.entries(audit('.widget-alone')).flatMap(([rule, details]) => details.map((detail) => ({ rule, kind: 'rule', detail })));";
                     "const shape = probe({ pane: '.widget-alone', inset: innerWidth < 672 ? 12 : 16, top: 8 });";
                     "for (const [kind, details] of Object.entries(shape)) if (kind !== 'marks' && Array.isArray(details)) for (const detail of details) { const rule = probeRule(kind, detail); if (rule) filed.push({ rule, kind, detail }); }";
                     "return filed;";
                     "})()";
                   ])
            in
            let ran source run = Lwt.bind (evaluate tab source) (function Error _ as failed -> Lwt.return failed | Ok _ -> evaluate tab run) in
            let+ axe =
              Lwt.map Result.ok
                (kept
                   (ran Scripts.axe
                      "(async () => { const result = await axe.run(document, { resultTypes: ['violations'], runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'] } }); return result.violations.map((violation) => ({ rule: violation.id, impact: violation.impact || 'moderate', help: violation.help, places: violation.nodes.slice(0, 5).map((node) => node.target.join(' ')) })); })()"))
            and+ ibm =
              Lwt.map Result.ok
                (kept
                   (ran Scripts.ace
                      "(async () => { const report = await new ace.Checker().check(document, ['IBM_Accessibility']); const rules = {}; for (const result of report.results) { if (result.value[0] !== 'VIOLATION' || result.value[1] !== 'FAIL') continue; const rule = rules[result.ruleId] || (rules[result.ruleId] = { rule: result.ruleId, help: result.message, places: [] }); if (result.path && result.path.dom && rule.places.length < 5) rule.places.push(result.path.dom); } return Object.values(rules); })()"))
            in
            Some (Derived.merged ~own:[] (Measured.checked_to_json { axe; ibm; carbon = Derived.Foreign.taken filed }) audited)
      in
      let* styles = evaluate tab Scripts.styles in
      let* png = screenshot tab None in
      Lwt.return_ok { viewport; png; measured; styles; blocked = blocked tab })
