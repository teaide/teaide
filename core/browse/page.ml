open Lwt.Syntax
open Jsonkit.Primitives
open Derived.Lenient

(** What the probe's script answers: a box on the page, an element found or hit, a step of its crumbs, and an element of a band. *)
type box = { x : float; [@default 0.] y : float; [@default 0.] width : float; [@default 0.] height : float [@default 0.] } [@@deriving of_json]

type crumb = { node : float; [@default 0.] label : string [@default ""] } [@@deriving of_json]

type spot = {
  node : float; [@default 0.]
  path : int list; [@default []]
  box : box; [@default { x = 0.; y = 0.; width = 0.; height = 0. }]
  tag : string; [@default ""]
  name : string; [@default ""]
  html : string; [@default ""]
  styles : string; [@default ""]
  source : string option; [@option]
  crumbs : crumb list; [@default []]
}
[@@deriving of_json]

type hit = { box : box; [@default { x = 0.; y = 0.; width = 0.; height = 0. }] tag : string [@default ""] } [@@deriving of_json]
type element = { path : int list; box : box [@default { x = 0.; y = 0.; width = 0.; height = 0. }] } [@@deriving of_json]
type scrolled = { x : float; [@default 0.] y : float [@default 0.] } [@@deriving of_json]

(** A pin as its file tells it. *)
type pinned = {
  pin : int;
  by : string;
  page : string;
  element : string;
  selector : string option; [@option] [@drop_default]
  html : string option; [@option] [@drop_default]
  styles : string option; [@option] [@drop_default]
  source : string option; [@option] [@drop_default]
  words : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type aim = Ref of int | Selector of string
type done_ = { step : string; url : string; output : string }

(** The browser once started: its connection and the DevTools session of its one tab. *)
type running = { cdp : Cdp.t; tab : string }

(** Whether the screencast runs: only while someone looked in the last 3 seconds. *)
type cast = Still | Casting

(** Whether the person's pointer holds a button down, so a move drags. *)
type pressed = Up | Down

(** What a person picked last: the pick and its crop as base64 PNG. *)
type picked = { pick : Protocol.page_pick; png : string }

(** An element as the page's probe describes it. *)
type found = {
  node : int;
  path : int list;
  box : Protocol.browser_box;
  tag : string;
  name : string;
  html : string;
  styles : string;
  source : string option;
  crumbs : Protocol.browser_crumb list;
}

(** Whether Chrome is being told what the hand did. *)
type telling = Told | Telling

type t = {
  mutable hand : Hand.t;
  mutable telling : telling;
  told : unit Lwt_condition.t;
  mutable rested : float;  (** When Chrome last heard all the hand did. *)
  mutable viewport : Viewport.t;
  mutable marks : Protocol.browser_mark list;  (** Where the open pins' elements were when the page last answered. *)
  profile : string;
  console_file : string;
  journal : Protocol.body -> unit;
  mutable started : (running, string) result Lwt.t option;
  mutable cdp : Cdp.t option;
  mutable seq : int;
  mutable jpeg : string;
  changed : unit Lwt_condition.t;
  loaded : unit Lwt_condition.t;
  handed : unit Lwt_condition.t;
  mutable looked : float;
  mutable cast : cast;
  mutable url : string;
  mutable title : string;
  mutable driver : Protocol.browser_driver;
  mutable last_agent : string option;
  mutable pressed : pressed;
  mutable pointers : (Protocol.browser_pointer * float) list;
  mutable console : Protocol.browser_line list;  (** Newest first, at most 200. *)
  mutable network : (string * float * Protocol.browser_request) list;  (** Newest first, at most 200: request id, start, request. *)
  mutable refs : (int * string) list;  (** The names of the last snapshot's refs. *)
  mutable picks : (string * picked) list;
  mutable pins : (Protocol.page_pin * Protocol.pin_resolver option) list;
}

let failed tool report = Protocol.Tool_failed { integration = "browser"; tool; report }

let create ~profile ~console ~journal ~past =
  {
    hand = Hand.still;
    telling = Told;
    told = Lwt_condition.create ();
    rested = 0.;
    viewport = Viewport.default;
    marks = [];
    profile;
    console_file = console;
    journal;
    started = None;
    cdp = None;
    seq = 0;
    jpeg = "";
    changed = Lwt_condition.create ();
    loaded = Lwt_condition.create ();
    handed = Lwt_condition.create ();
    looked = 0.;
    cast = Still;
    url = "about:blank";
    title = "";
    driver = Nobody_drives;
    last_agent = None;
    pressed = Up;
    pointers = [];
    console = [];
    network = [];
    refs = [];
    picks = [];
    pins =
      List.fold_left
        (fun pins (body : Protocol.body) ->
          match body with
          | Browser_pinned { pin } -> pins @ [ (pin, None) ]
          | Browser_pin_resolved { pin; by } -> List.map (fun ((kept : Protocol.page_pin), resolved) -> if kept.pin = pin then (kept, Some by) else (kept, resolved)) pins
          | _ -> pins)
        [] past;
  }

let shown url =
  Option.fold ~none:url
    ~some:(fun at -> String.sub url (at + 3) (String.length url - at - 3))
    (List.find_map (fun at -> if String.sub url at 3 = "://" then Some at else None) (List.init (max 0 (String.length url - 3)) Fun.id))

let rec made dir =
  match Unix.mkdir dir 0o700 with
  | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
  | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
      made (Filename.dirname dir);
      made dir
  | exception Unix.Unix_error _ -> ()

let send (run : running) name params = Lwt.map (Result.map_error Cdp.explained) (Cdp.send run.cdp (Tab run.tab) name params)
let read of_json = Result.map (fun answer -> Result.to_option (Derived.Foreign.read of_json answer))
let metrics (viewport : Viewport.t) = (Devtools.metrics_to_json { width = viewport.width; height = viewport.height; device_scale_factor = 1; mobile = false } :> Yojson.Safe.t)

(** The events of the DevTools protocol a page listens to; any other goes unheard. *)
module Heard = struct
  type t =
    | Screencast_frame [@name "Page.screencastFrame"]
    | Frame_navigated [@name "Page.frameNavigated"]
    | Load_event_fired [@name "Page.loadEventFired"]
    | Console_api_called [@name "Runtime.consoleAPICalled"]
    | Exception_thrown [@name "Runtime.exceptionThrown"]
    | Entry_added [@name "Log.entryAdded"]
    | Request_will_be_sent [@name "Network.requestWillBeSent"]
    | Response_received [@name "Network.responseReceived"]
    | Loading_finished [@name "Network.loadingFinished"]
    | Loading_failed [@name "Network.loadingFailed"]
  [@@deriving of_json] [@@compact_variants]
end

let rec running t =
  let start t =
    let heard t ~session name params =
      let requested t id change =
        t.network <- List.map (fun (known, start, request) -> if known = id then (known, start, change start request) else (known, start, request)) t.network in
      let logged t (line : Protocol.browser_line) =
        t.console <- List.filteri (fun at _ -> at < 200) (line :: t.console);
        try
          made (Filename.dirname t.console_file);
          Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_append ] 0o600 t.console_file (fun out ->
              Out_channel.output_string out (Printf.sprintf "[%s] %s\n" line.level line.text))
        with Sys_error _ -> () in
      let path_of url =
        let rest = shown url in
        Option.fold ~none:"/" ~some:(fun slash -> String.sub rest slash (String.length rest - slash)) (String.index_opt rest '/') in
      let read of_json = Result.to_option (Derived.Foreign.read of_json params) in
      let said = Option.value ~default:"" in
      match Derived.Word.read Heard.of_json name with
      | Some Screencast_frame ->
          Option.iter
            (fun (frame : Devtools.frame) ->
              let device = Option.value ~default:{ Devtools.device_width = 0.; device_height = 0. } frame.metadata in
              (match (int_of_float (Float.round device.device_width), int_of_float (Float.round device.device_height)) with
              | framed when framed = (t.viewport.width, t.viewport.height) ->
                  t.seq <- t.seq + 1;
                  t.jpeg <- said frame.data;
                  Lwt_condition.broadcast t.changed ()
              | _ -> ());
              Option.iter
                (fun cdp ->
                  Option.iter
                    (fun (session, session_id) ->
                      Lwt.async (fun () -> Lwt.map ignore (Cdp.send cdp (Tab session) "Page.screencastFrameAck" (Devtools.acked_to_json { session_id } :> Yojson.Safe.t))))
                    (Option.bind session (fun session -> Option.map (fun id -> (session, id)) frame.session_id)))
                t.cdp)
            (read Devtools.frame_of_json)
      | Some Frame_navigated ->
          Option.iter
            (fun ({ frame } : Devtools.navigated) ->
              match frame.parent_id with
              | None ->
                  t.url <- said frame.url;
                  t.refs <- []
              | Some _ -> ())
            (read Devtools.navigated_of_json)
      | Some Load_event_fired ->
          Lwt_condition.broadcast t.loaded ();
          Option.iter
            (fun cdp ->
              Option.iter
                (fun session ->
                  Lwt.async (fun () ->
                      Lwt.map
                        (Result.iter (fun answer ->
                             t.title <-
                               (match Derived.Foreign.read Devtools.evaluated_of_json answer with
                               | Ok { result = Some { value = Some (Foreign (`String title)); _ }; _ } -> title
                               | Ok _ | Error _ -> "")))
                        (Cdp.send cdp (Tab session) "Runtime.evaluate"
                           (Devtools.evaluating_to_json { expression = "document.title"; await_promise = None; return_by_value = true } :> Yojson.Safe.t))))
                session)
            t.cdp
      | Some Console_api_called ->
          Option.iter
            (fun (called : Devtools.console) ->
              let words =
                List.map
                  (fun (argument : Devtools.remote) ->
                    match argument.value with Some (Foreign (`String value)) -> value | None -> said argument.description | Some (Foreign value) -> Yojson.Basic.to_string value)
                  (Option.value ~default:[] called.args)
              in
              logged t
                {
                  level = (match said called.type_ with "warning" -> "warning" | "error" | "assert" -> "error" | "info" -> "info" | "debug" -> "debug" | _ -> "log");
                  text = String.concat " " words;
                })
            (read Devtools.console_of_json)
      | Some Exception_thrown ->
          let thrown = Option.bind (read Devtools.excepted_of_json) (fun (excepted : Devtools.excepted) -> excepted.exception_details) in
          logged t
            {
              level = "error";
              text =
                (match Option.bind (Option.bind thrown (fun (thrown : Devtools.thrown) -> thrown.exception_)) (fun (described : Devtools.described) -> described.description) with
                | None | Some "" -> said (Option.bind thrown (fun (thrown : Devtools.thrown) -> thrown.text))
                | Some described -> described);
            }
      | Some Entry_added ->
          Option.iter
            (fun ({ entry } : Devtools.logged) -> logged t { level = (match said entry.level with "verbose" -> "debug" | level -> level); text = said entry.text })
            (read Devtools.logged_of_json)
      | Some Request_will_be_sent ->
          Option.iter
            (fun (sent : Devtools.sent) ->
              let request = Option.value ~default:{ Devtools.method_ = None; url = None } sent.request in
              match String.starts_with ~prefix:"data:" (said request.url) with
              | true -> ()
              | false ->
                  t.network <-
                    List.filteri (fun at _ -> at < 200)
                      ((said sent.request_id, Option.value ~default:0. sent.timestamp, { Protocol.verb = said request.method_; status = 0; path = path_of (said request.url); ms = 0 })
                      :: t.network))
            (read Devtools.sent_of_json)
      | Some Response_received ->
          Option.iter
            (fun (received : Devtools.received) ->
              let status = int_of_float (Option.value ~default:0. (Option.bind received.response (fun (response : Devtools.status) -> response.status))) in
              requested t (said received.request_id) (fun _ (request : Protocol.browser_request) -> { request with status }))
            (read Devtools.received_of_json)
      | Some (Loading_finished | Loading_failed) ->
          Option.iter
            (fun (loaded : Devtools.loaded) ->
              let ended = Option.value ~default:0. loaded.timestamp in
              requested t (said loaded.request_id) (fun start (request : Protocol.browser_request) -> { request with ms = Duration.to_ms (Duration.between start ended) }))
            (read Devtools.loaded_of_json)
      | None -> () in
    made t.profile;
    match Cdp.start ~profile:t.profile ~heard:(fun ~session name params -> heard t ~session name params) with
    | Error error -> Lwt.return_error (Cdp.explained error)
    | Ok cdp ->
        t.cdp <- Some cdp;
        let open Lwt_result.Syntax in
        let answered of_json asked = Lwt.map (fun answer -> Result.bind (Result.map_error Cdp.explained answer) (fun answer -> Result.map_error (fun (`Derived _) -> "the browser answered something else") (Derived.Foreign.read of_json answer))) asked in
        let* created = answered Devtools.created_of_json (Cdp.send cdp Browser_itself "Target.createTarget" (Devtools.creating_to_json { url = "about:blank" } :> Yojson.Safe.t)) in
        let* attached =
          answered Devtools.attached_of_json (Cdp.send cdp Browser_itself "Target.attachToTarget" (Devtools.attaching_to_json { target_id = created.target_id; flatten = true } :> Yojson.Safe.t))
        in
        let run = { cdp; tab = attached.session_id } in
        let* () =
          Lwt_list.fold_left_s
            (fun sent (name, params) -> match sent with Error _ -> Lwt.return sent | Ok () -> Lwt.map (Result.map ignore) (send run name params))
            (Ok ())
            [
              ("Page.enable", Derived.no_fields);
              ("Runtime.enable", Derived.no_fields);
              ("Network.enable", Derived.no_fields);
              ("Log.enable", Derived.no_fields);
              ("Accessibility.enable", Derived.no_fields);
              ("Emulation.setDeviceMetricsOverride", metrics t.viewport);
            ]
        in
        Lwt_condition.broadcast t.changed ();
        Lwt.return_ok run in
  match t.started with
  | None ->
      let started = start t in
      t.started <- Some started;
      started
  | Some started -> (
      let* run = started in
      match run with
      | Ok { cdp; _ } when Cdp.running cdp = `Running -> Lwt.return run
      | Ok _ | Error _ ->
          t.started <- None;
          running t)

let evaluate run expression =
  Lwt.map
    (fun answer ->
      Result.bind answer (fun evaluated ->
          match Derived.Foreign.read Devtools.evaluated_of_json evaluated with
          | Ok { exception_details = Some thrown; _ } ->
              Error
                (match Option.bind thrown.exception_ (fun (described : Devtools.described) -> described.description) with
                | None | Some "" -> Option.value ~default:"" thrown.text
                | Some described -> described)
          | Ok { result; exception_details = None } -> Ok (Option.value ~default:(Derived.Foreign.Foreign `Null) (Option.bind result (fun (result : Devtools.remote) -> result.value)))
          | Error (`Derived _) -> Ok (Derived.Foreign.Foreign `Null)))
    (send run "Runtime.evaluate" (Devtools.evaluating_to_json { expression; await_promise = Some true; return_by_value = true } :> Yojson.Safe.t))

let probe run call = evaluate run ("(" ^ Probe.script ^ ")." ^ call)

let box_of (box : box) : Protocol.browser_box = { x = box.x; y = box.y; width = box.width; height = box.height }

let found_of found =
  Option.map
    (fun (found : spot) ->
      {
        node = int_of_float found.node;
        path = found.path;
        box = box_of found.box;
        tag = found.tag;
        name = found.name;
        html = found.html;
        styles = found.styles;
        source = found.source;
        crumbs = List.map (fun (crumb : crumb) -> { Protocol.node = int_of_float crumb.node; label = crumb.label }) found.crumbs;
      })
    (Result.to_option (Derived.Foreign.read spot_of_json found))

let ( let*! ) answer next = Lwt.bind answer (function Ok value -> next value | Error report -> Lwt.return_error report)
let problem tool answer = Lwt.map (Result.map_error (failed tool)) answer

let drive t driver said =
  t.driver <- driver;
  t.journal (Browser_driven { driver; said });
  Lwt_condition.broadcast t.handed ()

let takes t ~(by : Protocol.steerer) said = function
  | `Always -> drive t (Person_drives { by }) said
  | `When_taken -> (
      match t.driver with Person_drives { by = held } when held.person = by.person -> () | Nobody_drives | Agent_drives _ | Person_drives _ -> drive t (Person_drives { by }) said)

let filmed t run =
  Lwt.map
    (Result.iter_error (fun report ->
         t.cast <- Still;
         prerr_endline ("teaide: the shared browser gives no picture yet: " ^ report)))
    (send run "Page.startScreencast"
       (Devtools.screencast_to_json { format = "jpeg"; quality = 70; max_width = t.viewport.width; max_height = t.viewport.height; every_nth_frame = 1 } :> Yojson.Safe.t))

let fit t ~width ~height =
  let viewport = Viewport.of_window ~width ~height in
  problem "fit"
    (match (viewport = t.viewport, t.started) with
    | true, _ -> Lwt.return_ok ()
    | false, None ->
        t.viewport <- viewport;
        Lwt.return_ok ()
    | false, Some _ -> (
        let*! run = running t in
        t.viewport <- viewport;
        t.jpeg <- "";
        let*! _ = send run "Emulation.setDeviceMetricsOverride" (metrics viewport) in
        match t.cast with
        | Still -> Lwt.return_ok ()
        | Casting ->
            let*! _ = send run "Page.stopScreencast" Derived.no_fields in
            Lwt.map Result.ok (filmed t run)))

let look t ~(by : Protocol.steerer) ~after =
  let marked run =
    match List.filter_map (fun ((pin : Protocol.page_pin), resolved) -> match (resolved, pin.url = t.url) with None, true -> Some pin | _ -> None) t.pins with
    | [] -> Lwt.return []
    | pins ->
        Lwt.map
          (function
            | Ok (Derived.Foreign.Foreign (`List boxes)) when List.length boxes = List.length pins ->
                List.filter_map Fun.id
                  (List.map2
                     (fun (pin : Protocol.page_pin) box ->
                       match pin.selector with
                       | "" -> Some { Protocol.pin = pin.pin; box = pin.box }
                       | _ -> Option.map (fun box -> { Protocol.pin = pin.pin; box = box_of box }) (Result.to_option (Derived.Foreign.read box_of_json (Foreign box))))
                     pins boxes)
            | Ok _ | Error _ -> t.marks)
          (probe run ("boxes(" ^ Yojson.Safe.to_string (`List (List.map (fun (pin : Protocol.page_pin) -> `String pin.selector) pins)) ^ ")"))
  in
  let settled run =
    let seq = t.seq in
    let* marks = marked run in
    match t.seq = seq with true -> Lwt.return marks | false -> marked run
  in
  let casting t run =
    t.looked <- Unix.gettimeofday ();
    match t.cast with
    | Casting -> Lwt.return_unit
    | Still ->
        t.cast <- Casting;
        let rec watched () =
          let* () = Duration.sleep (Duration.of_seconds 1.) in
          match Duration.compare (Duration.between t.looked (Unix.gettimeofday ())) (Duration.of_seconds 3.) > 0 with
          | false -> watched ()
          | true ->
              t.cast <- Still;
              Lwt.map ignore (send run "Page.stopScreencast" Derived.no_fields)
        in
        let+ () = filmed t run in
        (match t.cast with Casting -> Lwt.async watched | Still -> ()) in
  problem "look"
    (let*! run = match t.started with None -> Lwt.return_ok None | Some _ -> Lwt.map (Result.map Option.some) (running t) in
     let* () = Option.fold ~none:Lwt.return_unit ~some:(casting t) run in
     let* () = match t.seq > after with true -> Lwt.return_unit | false -> Duration.timeout (Duration.of_seconds 2.) ~late:() (Lwt_condition.wait t.changed) in
     let* marks = Option.fold ~none:(Lwt.return []) ~some:(fun run -> Duration.timeout (Duration.of_ms 300) ~late:t.marks (settled run)) run in
     t.marks <- marks;
     let now = Unix.gettimeofday () in
     Lwt.return_ok
       (Protocol.Browser_frame
          {
            project = None;
            seq = t.seq;
            image = (match t.seq > after && t.jpeg <> "" with true -> Some ("data:image/jpeg;base64," ^ t.jpeg) | false -> None);
            width = t.viewport.width;
            height = t.viewport.height;
            url = t.url;
            title = t.title;
            driver = t.driver;
            pointers = List.filter_map (fun ((pointer : Protocol.browser_pointer), at) -> if pointer.person <> by.person && now -. at < 30. then Some pointer else None) t.pointers;
            marks;
            pins = List.fold_left (fun said (_, resolved) -> said + Option.fold ~none:1 ~some:(fun _ -> 2) resolved) 0 t.pins;
            console = List.length t.console;
            network = List.length t.network;
          }))

let address url =
  match String.contains url ':' && (String.starts_with ~prefix:"about:" url || List.exists (fun scheme -> String.starts_with ~prefix:scheme url) [ "http://"; "https://"; "file://" ]) with
  | true -> url
  | false -> "http://" ^ url

let navigated t run url =
  let loaded = Lwt_condition.wait t.loaded in
  let*! answer = send run "Page.navigate" (Devtools.navigating_to_json { url = address url } :> Yojson.Safe.t) in
  match Option.bind (Result.to_option (Derived.Foreign.read Devtools.gone_of_json answer)) (fun (gone : Devtools.gone) -> gone.error_text) |> Option.value ~default:"" with
  | "" ->
      let* () = Duration.timeout (Duration.of_seconds 15.) ~late:() loaded in
      Lwt.return_ok ()
  | failure -> Lwt.return_error (failure ^ " (" ^ address url ^ ")")

let opened t ~by url =
  problem "open"
    (let*! run = running t in
     takes t ~by ("opened " ^ shown (address url)) `Always;
     navigated t run url)

let keys = [ ("Enter", (13, "\r")); ("Backspace", (8, "")); ("Tab", (9, "\t")); ("Escape", (27, "")); ("ArrowLeft", (37, "")); ("ArrowUp", (38, "")); ("ArrowRight", (39, "")); ("ArrowDown", (40, "")); ("Delete", (46, "")); ("Home", (36, "")); ("End", (35, "")); ("PageUp", (33, "")); ("PageDown", (34, "")) ]

let pressed_key run key =
  match List.assoc_opt key keys with
  | None -> Lwt.return_ok ()
  | Some (code, typed) ->
      let event type_ text =
        send run "Input.dispatchKeyEvent"
          (Devtools.key_to_json { type_; key = Some key; code = Some key; windows_virtual_key_code = Some code; text; commands = None } :> Yojson.Safe.t)
      in
      let*! _ = match typed with "" -> event "rawKeyDown" None | typed -> event "keyDown" (Some typed) in
      Lwt.map (Result.map ignore) (event "keyUp" None)

let clicked run (x, y) =
  let mouse type_ button click_count =
    send run "Input.dispatchMouseEvent" (Devtools.mouse_to_json { type_; x; y; button; click_count; delta_x = None; delta_y = None } :> Yojson.Safe.t)
  in
  let*! _ = mouse "mouseMoved" None None in
  let*! _ = mouse "mousePressed" (Some "left") (Some 1) in
  Lwt.map (Result.map ignore) (mouse "mouseReleased" (Some "left") (Some 1))

let input t ~by (input : Protocol.browser_input) =
  let heard run (input : Protocol.browser_input) =
    let mouse (event : Devtools.mouse) = Lwt.map (Result.map ignore) (send run "Input.dispatchMouseEvent" (Devtools.mouse_to_json event :> Yojson.Safe.t)) in
    let at type_ x y = { Devtools.type_; x; y; button = None; click_count = None; delta_x = None; delta_y = None } in
    match input with
    | Input_down { x; y } ->
        t.pressed <- Down;
        mouse { (at "mousePressed" x y) with button = Some "left"; click_count = Some 1 }
    | Input_up { x; y } ->
        t.pressed <- Up;
        mouse { (at "mouseReleased" x y) with button = Some "left"; click_count = Some 1 }
    | Input_move { x; y } -> mouse { (at "mouseMoved" x y) with button = Some (match t.pressed with Down -> "left" | Up -> "none") }
    | Input_wheel { x; y; dx; dy } -> mouse { (at "mouseWheel" x y) with delta_x = Some dx; delta_y = Some dy }
    | Input_text { text } -> Lwt.map (Result.map ignore) (send run "Input.insertText" (Devtools.inserting_to_json { text } :> Yojson.Safe.t))
    | Input_key { key } -> pressed_key run key
    | Input_edit { edit } ->
        let command = match edit with Edit_select_all -> "selectAll" | Edit_undo -> "undo" | Edit_redo -> "redo" in
        Lwt.map (Result.map ignore)
          (send run "Input.dispatchKeyEvent"
             (Devtools.key_to_json { type_ = "rawKeyDown"; key = None; code = None; windows_virtual_key_code = None; text = None; commands = Some [ command ] } :> Yojson.Safe.t))
  in
  let shown_at_rest run =
    let rested = Unix.gettimeofday () in
    t.rested <- rested;
    let* () = Duration.sleep (Duration.of_ms 120) in
    match (t.telling, t.cast, t.rested = rested) with
    | Told, Casting, true ->
        let viewport = t.viewport in
        Lwt.map
          (function
            | Ok (Some ({ data } : Devtools.shot)) when t.viewport = viewport ->
                t.seq <- t.seq + 1;
                t.jpeg <- data;
                Lwt_condition.broadcast t.changed ()
            | Ok _ | Error _ -> ())
          (Lwt.map (read Devtools.shot_of_json) (send run "Page.captureScreenshot" (Devtools.shooting_to_json { format = "jpeg"; quality = Some 70; clip = None; capture_beyond_viewport = None } :> Yojson.Safe.t)))
    | (Told | Telling), (Still | Casting), _ -> Lwt.return_unit
  in
  let rec telling run =
    match Hand.next t.hand with
    | None ->
        t.telling <- Told;
        Lwt_condition.broadcast t.told ();
        shown_at_rest run
    | Some (first, rest) ->
        t.hand <- rest;
        let* told = Duration.timeout (Duration.of_seconds 1.) ~late:(Ok ()) (heard run first) in
        Result.iter_error (fun report -> prerr_endline ("teaide: the shared browser did not take an input: " ^ report)) told;
        telling run
  in
  match input with
  | Input_key { key } when not (List.mem_assoc key keys) -> Lwt.return_ok ()
  | _ ->
  problem "input"
    (let*! run = running t in
     (match input with
     | Input_down { x; y } -> takes t ~by (Printf.sprintf "clicked the page at %.0f, %.0f" x y) `Always
     | Input_wheel _ -> takes t ~by "scrolled the page" `When_taken
     | Input_text _ -> takes t ~by "typed on the page" `When_taken
     | Input_key { key } -> takes t ~by ("pressed " ^ key) `When_taken
     | Input_edit _ -> takes t ~by "edited the page" `When_taken
     | Input_up _ | Input_move _ -> ());
     t.hand <- Hand.add input t.hand;
     (match t.telling with
     | Telling -> ()
     | Told ->
         t.telling <- Telling;
         Lwt.async (fun () -> telling run));
     Lwt.return_ok ())

let copied t ~by (take : Protocol.browser_take) =
  let selected =
    {|(() => {
      let page = document, at = page.activeElement;
      for (;;) {
        if (at?.shadowRoot?.activeElement) at = at.shadowRoot.activeElement;
        else if (at?.contentDocument) { page = at.contentDocument; at = page.activeElement; }
        else break;
      }
      if (at?.type === "password") return "";
      if (typeof at?.selectionStart === "number") return at.value.slice(at.selectionStart, at.selectionEnd);
      return String(page.getSelection() ?? "");
    })()|}
  in
  let* read =
    problem "copy"
      (let*! run = running t in
       let* () = match t.telling with Told -> Lwt.return_unit | Telling -> Duration.timeout (Duration.of_seconds 3.) ~late:() (Lwt_condition.wait t.told) in
       Lwt.map (Result.map (function Derived.Foreign.Foreign (`String text) -> text | Foreign _ -> "")) (evaluate run selected))
  in
  match (take, read) with
  | _, Error problem -> Lwt.return_error problem
  | Take_copy, Ok text | Take_cut, Ok ("" as text) -> Lwt.return_ok (Protocol.Browser_copied { text })
  | Take_cut, Ok text -> Lwt.map (Result.map (fun () -> Protocol.Browser_copied { text })) (input t ~by (Input_key { key = "Delete" }))

let went t ~by (go : Protocol.browser_go) =
  problem "go"
    (let*! run = running t in
     let stepped by_ said =
       let*! history = Lwt.map (read Devtools.history_of_json) (send run "Page.getNavigationHistory" Derived.no_fields) in
       let history = Option.value ~default:{ Devtools.current_index = 0; entries = None } history in
       match List.nth_opt (Option.value ~default:[] history.entries) (history.current_index + by_) with
       | None -> Lwt.return_ok ()
       | Some entry ->
           takes t ~by said `When_taken;
           Lwt.map (Result.map ignore) (send run "Page.navigateToHistoryEntry" (Devtools.entering_to_json { entry_id = entry.id } :> Yojson.Safe.t))
     in
     match go with
     | Go_back -> stepped (-1) "went back"
     | Go_forward -> stepped 1 "went forward"
     | Go_reload ->
         takes t ~by "reloaded the page" `When_taken;
         Lwt.map (Result.map ignore) (send run "Page.reload" Derived.no_fields))

let hand_back t ~(by : Protocol.steerer) =
  match t.driver with
  | Person_drives _ | Nobody_drives -> drive t (Option.fold ~none:Protocol.Nobody_drives ~some:(fun agent -> Protocol.Agent_drives { agent }) t.last_agent) (by.name ^ " handed the browser back")
  | Agent_drives _ -> ()

let banded run (band : Protocol.browser_box) =
  let*! elements =
    probe run
      (Printf.sprintf "band({x:%f,y:%f,width:%f,height:%f})" band.x band.y band.width band.height)
  in
  Lwt.return_ok
    (Region.taken ~band
       (List.map
          (fun (element : element) -> { Region.path = element.path; box = box_of element.box })
          (Result.value ~default:[] (Derived.Foreign.read (list_of_json element_of_json) elements))))

let region_tag count (box : Protocol.browser_box) = Printf.sprintf "Region · %d element%s · %.0f × %.0f" count (match count with 1 -> "" | _ -> "s") box.width box.height

let hover t ~(by : Protocol.steerer) ~x ~y (aim : Protocol.browser_aim) =
  let pointed outline =
    t.pointers <- ({ Protocol.person = by.person; name = by.name; x; y; outline }, Unix.gettimeofday ()) :: List.filter (fun ((pointer : Protocol.browser_pointer), _) -> pointer.person <> by.person) t.pointers;
    Lwt_condition.broadcast t.changed ();
    Lwt.return_ok (Protocol.Browser_hit { outline })
  in
  problem "hover"
    (match aim with
    | Aim_pointing -> pointed None
    | Aim_picking ->
        let*! run = running t in
        let*! hit = probe run (Printf.sprintf "hit(%f,%f)" x y) in
        pointed (Option.map (fun (hit : hit) -> { Protocol.box = box_of hit.box; tag = hit.tag }) (Result.to_option (Derived.Foreign.read hit_of_json hit)))
    | Aim_banding { box } ->
        let*! run = running t in
        let*! taken = banded run box in
        pointed (Some { box; tag = region_tag (List.length taken) box }))

let pick t ~(by : Protocol.steerer) (at : Protocol.browser_at) =
  let crop run (box : Protocol.browser_box) =
    let*! scroll = evaluate run "({x: scrollX, y: scrollY})" in
    let scroll = Result.value ~default:{ x = 0.; y = 0. } (Derived.Foreign.read scrolled_of_json scroll) in
    let left = Float.max 0. (box.x -. 8.) and top = Float.max 0. (box.y -. 8.) in
    let right = Float.min (float_of_int t.viewport.width) (box.x +. box.width +. 8.) and bottom = Float.min (float_of_int t.viewport.height) (box.y +. box.height +. 8.) in
    let*! shot =
      Lwt.map (read Devtools.shot_of_json)
        (send run "Page.captureScreenshot"
           (Devtools.shooting_to_json
              {
                format = "png";
                quality = None;
                clip = Some { x = left +. scroll.x; y = top +. scroll.y; width = Float.max 1. (right -. left); height = Float.max 1. (bottom -. top); scale = 1. };
                capture_beyond_viewport = None;
              }
             :> Yojson.Safe.t))
    in
    Lwt.return_ok (Option.fold ~none:"" ~some:(fun ({ data } : Devtools.shot) -> data) shot) in
  problem "pick"
    (let*! run = running t in
     let*! tree = probe run "skeleton()" in
     let selector path = Option.value ~default:"" (Option.bind (Selector.of_json (Derived.Foreign.given tree)) (fun root -> Selector.make root path)) in
     let one call =
       let*! found = probe run call in
       Lwt.return (Option.to_result ~none:"nothing is there to pick" (found_of found))
     in
     let*! target, chosen, tag, box, html, styles, source, path =
       match at with
       | At_point { x; y } ->
           let*! found = one (Printf.sprintf "at(%f,%f)" x y) in
           Lwt.return_ok (Protocol.Browser_element { node = found.node }, selector found.path, found.tag, found.box, found.html, found.styles, found.source, found.crumbs)
       | At_node { node } ->
           let*! found = one (Printf.sprintf "node(%d)" node) in
           Lwt.return_ok (Protocol.Browser_element { node = found.node }, selector found.path, found.tag, found.box, found.html, found.styles, found.source, found.crumbs)
       | At_region { box } ->
           let*! taken = banded run box in
           let*! all =
             Lwt_list.fold_left_s
               (fun gathered (element : Region.element) ->
                 match gathered with
                 | Error _ -> Lwt.return gathered
                 | Ok gathered ->
                     let*! found = one (Printf.sprintf "path(%s)" (Yojson.Safe.to_string (`List (List.map (fun step -> `Int step) element.path)))) in
                     Lwt.return_ok (gathered @ [ found ]))
               (Ok []) taken
           in
           let html = String.concat "\n" (List.map (fun found -> found.html) all) in
           Lwt.return_ok
             ( Protocol.Browser_region { count = List.length all },
               String.concat ", " (List.map (fun found -> selector found.path) all),
               region_tag (List.length all) box,
               box,
               (match String.length html > 2048 with true -> String.sub html 0 2047 ^ "…" | false -> html),
               Option.fold ~none:"" ~some:(fun found -> found.styles) (List.nth_opt all 0),
               List.find_map (fun found -> found.source) all,
               [] )
     in
     let*! png = crop run box in
     let pick = { Protocol.target; selector = chosen; tag; box; html; styles; crop = "data:image/png;base64," ^ png; source; path; url = t.url } in
     t.picks <- (by.person, { pick; png }) :: List.remove_assoc by.person t.picks;
     Lwt.return_ok (Protocol.Browser_picked { pick }))

let logs t =
  problem "logs"
    (let*! run = running t in
     let*! cookies = Lwt.map (fun answer -> Result.map_error Cdp.explained (read Devtools.cookies_of_json answer)) (Cdp.send run.cdp Browser_itself "Storage.getCookies" Derived.no_fields) in
     let domains =
       List.map
         (fun (cookie : Devtools.cookie) ->
           let domain = Option.value ~default:"" cookie.domain in
           if String.starts_with ~prefix:"." domain then String.sub domain 1 (String.length domain - 1) else domain)
         (Option.value ~default:[] (Option.bind cookies (fun (cookies : Devtools.cookies) -> cookies.cookies)))
     in
     Lwt.return_ok
       (Protocol.Browser_logged
          {
            console = List.rev t.console;
            network = List.rev_map (fun (_, _, request) -> request) t.network;
            sites = List.map (fun origin -> { Protocol.origin; cookies = List.length (List.filter (( = ) origin) domains) }) (List.sort_uniq compare domains);
          }))

let forget t origin =
  problem "forget"
    (let*! run = running t in
     let cleared origin =
       Lwt_list.iter_s
         (fun scheme -> Lwt.map ignore (Cdp.send run.cdp Browser_itself "Storage.clearDataForOrigin" (Devtools.clearing_to_json { origin = scheme ^ origin; storage_types = "all" } :> Yojson.Safe.t)))
         [ "http://"; "https://" ]
     in
     match origin with
     | Some origin ->
         let* () = cleared origin in
         Lwt.return_ok ()
     | None ->
         let*! sites = logs t |> Lwt.map (Result.map_error (fun _ -> "the browser's sites could not be read")) in
         let* () = match sites with Protocol.Browser_logged { sites; _ } -> Lwt_list.iter_s (fun (site : Protocol.browser_site) -> cleared site.origin) sites | _ -> Lwt.return_unit in
         let*! _ = Lwt.map (Result.map_error Cdp.explained) (Cdp.send run.cdp Browser_itself "Storage.clearCookies" Derived.no_fields) in
         Lwt.return_ok ())

let pin t ~(by : Protocol.steerer) ~words ~parts ~session ~keep =
  Option.to_result ~none:(failed "pin" "nothing is picked: point at an element first") (List.assoc_opt by.person t.picks)
  |> Fun.flip Result.bind (fun { pick; png } ->
         let number = 1 + List.fold_left (fun most ((pin : Protocol.page_pin), _) -> max most pin.pin) 0 t.pins in
         let parts = List.sort_uniq compare parts in
         let crop_upload = { Protocol.name = Printf.sprintf "pin-%d.png" number; media = "image/png"; data = png } in
         Result.map_error (failed "pin")
           (Option.fold ~none:(Ok None) ~some:(fun _ -> Result.map Option.some (keep crop_upload)) (List.find_opt (( = ) Protocol.Part_crop) parts))
         |> Result.map (fun (kept : Protocol.chat_attachment option) ->
                let given part value = match List.mem part parts with true -> value | false -> None in
                let file =
                  {
                    pin = number;
                    by = by.name;
                    page = pick.url;
                    element = pick.tag;
                    selector = given Protocol.Part_selector (Some pick.selector);
                    html = given Part_html (Some pick.html);
                    styles = given Part_styles (Some pick.styles);
                    source = given Part_source pick.source;
                    words = (match words with "" -> None | words -> Some words);
                  }
                in
                let pin =
                  {
                    Protocol.pin = number;
                    by;
                    session;
                    url = pick.url;
                    target = pick.target;
                    selector = pick.selector;
                    tag = pick.tag;
                    box = pick.box;
                    words;
                    parts;
                    source = pick.source;
                    crop = Option.fold ~none:"" ~some:(fun (kept : Protocol.chat_attachment) -> kept.file) kept;
                  }
                in
                t.journal (Browser_pinned { pin });
                t.pins <- t.pins @ [ (pin, None) ];
                Lwt_condition.broadcast t.changed ();
                ( pin,
                  { Protocol.name = Printf.sprintf "pin-%d.json" number; media = "application/vnd.teaide.pin+json"; data = Base64.encode_string (Yojson.Basic.to_string (pinned_to_json file)) }
                  :: Option.fold ~none:[] ~some:(fun _ -> [ crop_upload ]) kept )))

let resolve t ~(by : Protocol.pin_resolver) number =
  match List.find_opt (fun ((pin : Protocol.page_pin), _) -> pin.pin = number) t.pins with
  | None -> Error (Printf.sprintf "there is no pin %d" number)
  | Some (_, Some _) -> Error (Printf.sprintf "pin %d is resolved already" number)
  | Some (pin, None) -> (
      match by with
      | Resolved_by_person { by = who } when who.person <> pin.by.person ->
          Error (Printf.sprintf "only %s, who pinned it, or the agent fixing it resolves pin %d" pin.by.name number)
      | Resolved_by_person _ | Resolved_by_agent _ ->
          t.journal (Browser_pin_resolved { pin = number; by });
          t.pins <- List.map (fun ((kept : Protocol.page_pin), resolved) -> if kept.pin = number then (kept, Some by) else (kept, resolved)) t.pins;
          Lwt_condition.broadcast t.changed ();
          Ok ())

let pinned t = Protocol.Browser_pinned_all { project = None; pins = List.map (fun (pin, resolved) -> { Protocol.pin; resolved }) t.pins }
let pins t = List.filter_map (fun (pin, resolved) -> Option.fold ~none:(Some pin) ~some:(fun _ -> None) resolved) t.pins

let acting t ~agent =
  let deadline = Unix.gettimeofday () +. 120. in
  let rec waited () =
    match t.driver with
    | Person_drives { by } -> (
        match Unix.gettimeofday () > deadline with
        | true -> Lwt.return_error (by.name ^ " is driving the shared browser and has not handed it back: ask them to press Hand back, then try again")
        | false ->
            let* () = Duration.timeout (Duration.of_seconds 5.) ~late:() (Lwt_condition.wait t.handed) in
            waited ())
    | Nobody_drives | Agent_drives _ -> Lwt.return_ok ()
  in
  let*! () = waited () in
  (match t.driver with
  | Agent_drives { agent = held } when held = agent -> ()
  | Agent_drives _ | Nobody_drives | Person_drives _ ->
      t.last_agent <- Some agent;
      drive t (Agent_drives { agent }) (agent ^ " drives the browser"));
  running t

let agent_open t ~agent url =
  let*! run = acting t ~agent in
  let*! () = navigated t run url in
  Lwt.return_ok { step = "Opened " ^ shown (address url); url = t.url; output = t.title }

let agent_read t ~agent =
  let*! run = acting t ~agent in
  let*! tree = Lwt.map (read Devtools.tree_of_json) (send run "Accessibility.getFullAXTree" Derived.no_fields) in
  let nodes = Option.value ~default:[] (Option.bind tree (fun (tree : Devtools.tree) -> tree.nodes)) in
  let by_id = Hashtbl.create (List.length nodes) in
  List.iter (fun (node : Devtools.ax) -> Hashtbl.replace by_id (Option.value ~default:"" node.node_id) node) nodes;
  let value valued =
    match Option.bind valued (fun (valued : Devtools.valued) -> valued.value) with
    | Some (Foreign (`String said)) -> said
    | None -> ""
    | Some (Foreign other) -> Yojson.Basic.to_string other
  in
  let quiet = [ "generic"; "none"; "paragraph"; "group" ] in
  let rec lines depth above node =
    let role = value node.Devtools.role and name = String.trim (value node.name) in
    let children depth above =
      List.concat_map
        (fun id -> Option.fold ~none:[] ~some:(lines depth above) (Hashtbl.find_opt by_id id))
        (Option.value ~default:[] node.child_ids)
    in
    match ((match node.ignored with Some true -> `Hidden | Some false | None -> `Kept), role, name) with
    | _, ("InlineTextBox" | "LineBreak"), _ -> []
    | `Kept, "StaticText", "" -> []
    | `Kept, "StaticText", said when said = above -> []
    | `Kept, "StaticText", said -> [ (depth, Printf.sprintf "- text %S" said, None) ]
    | `Kept, role, "" when List.mem role quiet -> children depth above
    | `Kept, role, name ->
        let reference = Option.map (fun id -> (id, name)) node.backend_dom_node_id in
        (depth, Printf.sprintf "- %s%s%s" role (match name with "" -> "" | name -> Printf.sprintf " %S" name) (Option.fold ~none:"" ~some:(fun (id, _) -> Printf.sprintf " [ref=e%d]" id) reference), reference)
        :: children (depth + 1) name
    | `Hidden, _, _ -> children depth above
  in
  let all = Option.fold ~none:[] ~some:(lines 0 "") (List.nth_opt nodes 0) in
  t.refs <- List.filter_map (fun (_, _, reference) -> reference) all;
  let shown = List.filteri (fun at _ -> at < 600) all in
  Lwt.return_ok
    {
      step = Printf.sprintf "Read the page: %d elements" (List.length t.refs);
      url = t.url;
      output = String.concat "\n" (List.map (fun (depth, line, _) -> String.make (2 * max 0 depth) ' ' ^ line) shown);
    }

let aimed t run = function
  | Ref id ->
      let node = (Devtools.node_to_json { backend_node_id = id } :> Yojson.Safe.t) in
      let*! _ = send run "DOM.scrollIntoViewIfNeeded" node in
      let*! model = Lwt.map (read Devtools.boxed_of_json) (send run "DOM.getBoxModel" node) in
      let quad = Option.value ~default:[] (Option.bind (Option.bind model (fun (boxed : Devtools.boxed) -> boxed.model)) (fun (quad : Devtools.quad) -> quad.content)) in
      let xs = List.filteri (fun at _ -> at mod 2 = 0) quad and ys = List.filteri (fun at _ -> at mod 2 = 1) quad in
      let mean values = List.fold_left ( +. ) 0. values /. float_of_int (max 1 (List.length values)) in
      Lwt.return_ok ((mean xs, mean ys), Option.value ~default:(Printf.sprintf "e%d" id) (List.assoc_opt id t.refs))
  | Selector selector ->
      let*! found = probe run ("find(" ^ Yojson.Safe.to_string (`String selector) ^ ")") in
      Option.fold ~none:(Lwt.return_error ("nothing on the page matches " ^ selector))
        ~some:(fun found -> Lwt.return_ok ((found.box.x +. (found.box.width /. 2.), found.box.y +. (found.box.height /. 2.)), match found.name with "" -> selector | name -> name))
        (found_of found)

let agent_click t ~agent aim =
  let*! run = acting t ~agent in
  let*! point, name = aimed t run aim in
  let*! () = clicked run point in
  let* () = Duration.sleep (Duration.of_ms 300) in
  Lwt.return_ok { step = "Clicked " ^ name; url = t.url; output = "" }

let agent_type t ~agent aim ~text:typed ~submit =
  let*! run = acting t ~agent in
  let*! point, name = aimed t run aim in
  let*! () = clicked run point in
  let*! _ = send run "Input.insertText" (Devtools.inserting_to_json { text = typed } :> Yojson.Safe.t) in
  let*! () = match submit with `Submit -> pressed_key run "Enter" | `Stay -> Lwt.return_ok () in
  let* () = Duration.sleep (Duration.of_ms 300) in
  let quoted = match String.length typed > 40 with true -> String.sub typed 0 39 ^ "…" | false -> typed in
  Lwt.return_ok { step = Printf.sprintf "Typed “%s” into %s" quoted name; url = t.url; output = "" }

let agent_screenshot t ~agent =
  let*! run = acting t ~agent in
  let*! shot = Lwt.map (read Devtools.shot_of_json) (send run "Page.captureScreenshot" (Devtools.shooting_to_json { format = "jpeg"; quality = Some 70; clip = None; capture_beyond_viewport = None } :> Yojson.Safe.t)) in
  Lwt.return_ok ({ step = "Looked at the page"; url = t.url; output = t.title }, Option.fold ~none:"" ~some:(fun ({ data } : Devtools.shot) -> data) shot)

let agent_console t =
  let count level = List.length (List.filter (fun (line : Protocol.browser_line) -> line.level = level) t.console) in
  let counted level one = match count level with 0 -> [] | 1 -> [ "1 " ^ one ] | many -> [ Printf.sprintf "%d %ss" many one ] in
  Lwt.return_ok
    {
      step = "Read the console: " ^ (match counted "error" "error" @ counted "warning" "warning" with [] -> "no errors or warnings" | said -> String.concat ", " said);
      url = t.url;
      output = String.concat "\n" (List.rev_map (fun (line : Protocol.browser_line) -> Printf.sprintf "[%s] %s" line.level line.text) (List.filteri (fun at _ -> at < 100) t.console));
    }

let agent_network t =
  let line (request : Protocol.browser_request) = Printf.sprintf "%s %s %d · %d ms" request.verb request.path request.status request.ms in
  let requests = List.map (fun (_, _, request) -> request) t.network in
  Lwt.return_ok
    {
      step =
        "Read the network: "
        ^ Option.fold ~none:"no requests" ~some:line
            (Option.fold ~none:(List.nth_opt requests 0) ~some:Option.some (List.find_opt (fun (request : Protocol.browser_request) -> request.verb <> "GET") requests));
      url = t.url;
      output = String.concat "\n" (List.rev_map line (List.filteri (fun at _ -> at < 100) requests));
    }
