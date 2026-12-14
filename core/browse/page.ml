open Lwt.Syntax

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

let member key (json : Yojson.Safe.t) = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let text key json = match member key json with `String said -> said | _ -> ""
let number key json = match member key json with `Int n -> float_of_int n | `Float n -> n | _ -> 0.

let send (run : running) name params = Lwt.map (Result.map_error Cdp.explained) (Cdp.send run.cdp (Tab run.tab) name params)

let metrics (viewport : Viewport.t) = `Assoc [ ("width", `Int viewport.width); ("height", `Int viewport.height); ("deviceScaleFactor", `Int 1); ("mobile", `Bool false) ]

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
      match name with
      | "Page.screencastFrame" ->
          (match
             ( int_of_float (Float.round (number "deviceWidth" (member "metadata" params))),
               int_of_float (Float.round (number "deviceHeight" (member "metadata" params))) )
           with
          | framed when framed = (t.viewport.width, t.viewport.height) ->
              t.seq <- t.seq + 1;
              t.jpeg <- text "data" params;
              Lwt_condition.broadcast t.changed ()
          | _ -> ());
          Option.iter
            (fun cdp ->
              Option.iter
                (fun session -> Lwt.async (fun () -> Lwt.map ignore (Cdp.send cdp (Tab session) "Page.screencastFrameAck" (`Assoc [ ("sessionId", member "sessionId" params) ]))))
                session)
            t.cdp
      | "Page.frameNavigated" -> (
          match member "parentId" (member "frame" params) with
          | `Null ->
              t.url <- text "url" (member "frame" params);
              t.refs <- []
          | _ -> ())
      | "Page.loadEventFired" ->
          Lwt_condition.broadcast t.loaded ();
          Option.iter
            (fun cdp ->
              Option.iter
                (fun session ->
                  Lwt.async (fun () ->
                      Lwt.map
                        (Result.iter (fun answer -> t.title <- text "value" (member "result" answer)))
                        (Cdp.send cdp (Tab session) "Runtime.evaluate" (`Assoc [ ("expression", `String "document.title"); ("returnByValue", `Bool true) ]))))
                session)
            t.cdp
      | "Runtime.consoleAPICalled" ->
          let said =
            List.map
              (fun argument ->
                match member "value" argument with
                | `String value -> value
                | `Null -> text "description" argument
                | value -> Yojson.Safe.to_string value)
              (match member "args" params with `List args -> args | _ -> [])
          in
          logged t
            { level = (match text "type" params with "warning" -> "warning" | "error" | "assert" -> "error" | "info" -> "info" | "debug" -> "debug" | _ -> "log"); text = String.concat " " said }
      | "Runtime.exceptionThrown" ->
          let details = member "exceptionDetails" params in
          logged t { level = "error"; text = (match text "description" (member "exception" details) with "" -> text "text" details | described -> described) }
      | "Log.entryAdded" ->
          let entry = member "entry" params in
          logged t { level = (match text "level" entry with "verbose" -> "debug" | level -> level); text = text "text" entry }
      | "Network.requestWillBeSent" -> (
          let request = member "request" params in
          match String.starts_with ~prefix:"data:" (text "url" request) with
          | true -> ()
          | false ->
              t.network <-
                List.filteri (fun at _ -> at < 200)
                  ((text "requestId" params, number "timestamp" params, { Protocol.verb = text "method" request; status = 0; path = path_of (text "url" request); ms = 0 }) :: t.network))
      | "Network.responseReceived" ->
          let status = int_of_float (number "status" (member "response" params)) in
          requested t (text "requestId" params) (fun _ (request : Protocol.browser_request) -> { request with status })
      | "Network.loadingFinished" | "Network.loadingFailed" ->
          let ended = number "timestamp" params in
          requested t (text "requestId" params) (fun start (request : Protocol.browser_request) -> { request with ms = int_of_float ((ended -. start) *. 1000.) })
      | _ -> () in
    made t.profile;
    match Cdp.start ~profile:t.profile ~heard:(fun ~session name params -> heard t ~session name params) with
    | Error error -> Lwt.return_error (Cdp.explained error)
    | Ok cdp ->
        t.cdp <- Some cdp;
        let open Lwt_result.Syntax in
        let* created = Lwt.map (Result.map_error Cdp.explained) (Cdp.send cdp Browser_itself "Target.createTarget" (`Assoc [ ("url", `String "about:blank") ])) in
        let* attached =
          Lwt.map (Result.map_error Cdp.explained)
            (Cdp.send cdp Browser_itself "Target.attachToTarget" (`Assoc [ ("targetId", member "targetId" created); ("flatten", `Bool true) ]))
        in
        let run = { cdp; tab = text "sessionId" attached } in
        let* () =
          Lwt_list.fold_left_s
            (fun sent (name, params) -> match sent with Error _ -> Lwt.return sent | Ok () -> Lwt.map (Result.map ignore) (send run name params))
            (Ok ())
            [
              ("Page.enable", `Assoc []);
              ("Runtime.enable", `Assoc []);
              ("Network.enable", `Assoc []);
              ("Log.enable", `Assoc []);
              ("Accessibility.enable", `Assoc []);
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
                  match member "exceptionDetails" evaluated with
          | `Null -> Ok (member "value" (member "result" evaluated))
          | thrown -> Error (match text "description" (member "exception" thrown) with "" -> text "text" thrown | described -> described)))
    (send run "Runtime.evaluate" (`Assoc [ ("expression", `String expression); ("awaitPromise", `Bool true); ("returnByValue", `Bool true) ]))

let probe run call = evaluate run ("(" ^ Probe.script ^ ")." ^ call)

let box_of json : Protocol.browser_box = { x = number "x" json; y = number "y" json; width = number "width" json; height = number "height" json }

let found_of json =
  match json with
  | `Assoc _ ->
      Some
        {
          node = int_of_float (number "node" json);
          path = (match member "path" json with `List steps -> List.filter_map (function `Int step -> Some step | _ -> None) steps | _ -> []);
          box = box_of (member "box" json);
          tag = text "tag" json;
          name = text "name" json;
          html = text "html" json;
          styles = text "styles" json;
          source = (match member "source" json with `String source -> Some source | _ -> None);
          crumbs =
            (match member "crumbs" json with
            | `List crumbs -> List.map (fun crumb -> { Protocol.node = int_of_float (number "node" crumb); label = text "label" crumb }) crumbs
            | _ -> []);
        }
  | _ -> None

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
  Lwt.map (Result.map ignore)
    (send run "Page.startScreencast"
       (`Assoc [ ("format", `String "jpeg"); ("quality", `Int 70); ("maxWidth", `Int t.viewport.width); ("maxHeight", `Int t.viewport.height); ("everyNthFrame", `Int 1) ]))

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
            let*! _ = send run "Page.stopScreencast" (`Assoc []) in
            filmed t run))

let look t ~(by : Protocol.steerer) ~after =
  let marked run =
    match List.filter_map (fun ((pin : Protocol.page_pin), resolved) -> match (resolved, pin.url = t.url) with None, true -> Some pin | _ -> None) t.pins with
    | [] -> Lwt.return []
    | pins ->
        Lwt.map
          (function
            | Ok (`List boxes) when List.length boxes = List.length pins ->
                List.filter_map Fun.id
                  (List.map2
                     (fun (pin : Protocol.page_pin) box ->
                       match (pin.selector, box) with
                       | "", _ -> Some { Protocol.pin = pin.pin; box = pin.box }
                       | _, `Assoc _ -> Some { Protocol.pin = pin.pin; box = box_of box }
                       | _, _ -> None)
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
    | Casting -> Lwt.return_ok ()
    | Still ->
        t.cast <- Casting;
        let rec watched () =
          let* () = Lwt_unix.sleep 1. in
          match Unix.gettimeofday () -. t.looked > 3. with
          | false -> watched ()
          | true ->
              t.cast <- Still;
              Lwt.map ignore (send run "Page.stopScreencast" (`Assoc []))
        in
        Lwt.async watched;
        filmed t run in
  problem "look"
    (let*! run = match t.started with None -> Lwt.return_ok None | Some _ -> Lwt.map (Result.map Option.some) (running t) in
     let*! () = Option.fold ~none:(Lwt.return_ok ()) ~some:(casting t) run in
     let* () = match t.seq > after with true -> Lwt.return_unit | false -> Lwt.pick [ Lwt_condition.wait t.changed; Lwt_unix.sleep 2. ] in
     let* marks = Option.fold ~none:(Lwt.return []) ~some:(fun run -> Lwt.pick [ settled run; Lwt.map (fun () -> t.marks) (Lwt_unix.sleep 0.3) ]) run in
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
  let*! answer = send run "Page.navigate" (`Assoc [ ("url", `String (address url)) ]) in
  match text "errorText" answer with
  | "" ->
      let* () = Lwt.pick [ loaded; Lwt_unix.sleep 15. ] in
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
      let event kind extra = send run "Input.dispatchKeyEvent" (`Assoc ([ ("type", `String kind); ("key", `String key); ("code", `String key); ("windowsVirtualKeyCode", `Int code) ] @ extra)) in
      let*! _ = match typed with "" -> event "rawKeyDown" [] | typed -> event "keyDown" [ ("text", `String typed) ] in
      Lwt.map (Result.map ignore) (event "keyUp" [])

let clicked run (x, y) =
  let mouse kind extra = send run "Input.dispatchMouseEvent" (`Assoc ([ ("type", `String kind); ("x", `Float x); ("y", `Float y) ] @ extra)) in
  let*! _ = mouse "mouseMoved" [] in
  let*! _ = mouse "mousePressed" [ ("button", `String "left"); ("clickCount", `Int 1) ] in
  Lwt.map (Result.map ignore) (mouse "mouseReleased" [ ("button", `String "left"); ("clickCount", `Int 1) ])

let input t ~by (input : Protocol.browser_input) =
  let heard run (input : Protocol.browser_input) =
    let mouse kind x y extra = Lwt.map (Result.map ignore) (send run "Input.dispatchMouseEvent" (`Assoc ([ ("type", `String kind); ("x", `Float x); ("y", `Float y) ] @ extra))) in
    match input with
    | Input_down { x; y } ->
        t.pressed <- Down;
        mouse "mousePressed" x y [ ("button", `String "left"); ("clickCount", `Int 1) ]
    | Input_up { x; y } ->
        t.pressed <- Up;
        mouse "mouseReleased" x y [ ("button", `String "left"); ("clickCount", `Int 1) ]
    | Input_move { x; y } -> mouse "mouseMoved" x y [ ("button", `String (match t.pressed with Down -> "left" | Up -> "none")) ]
    | Input_wheel { x; y; dx; dy } -> mouse "mouseWheel" x y [ ("deltaX", `Float dx); ("deltaY", `Float dy) ]
    | Input_text { text } -> Lwt.map (Result.map ignore) (send run "Input.insertText" (`Assoc [ ("text", `String text) ]))
    | Input_key { key } -> pressed_key run key
    | Input_edit { edit } ->
        let command = match edit with Edit_select_all -> "selectAll" | Edit_undo -> "undo" | Edit_redo -> "redo" in
        Lwt.map (Result.map ignore) (send run "Input.dispatchKeyEvent" (`Assoc [ ("type", `String "rawKeyDown"); ("commands", `List [ `String command ]) ]))
  in
  let shown_at_rest run =
    let rested = Unix.gettimeofday () in
    t.rested <- rested;
    let* () = Lwt_unix.sleep 0.12 in
    match (t.telling, t.cast, t.rested = rested) with
    | Told, Casting, true ->
        let viewport = t.viewport in
        Lwt.map
          (function
            | Ok shot when t.viewport = viewport ->
                t.seq <- t.seq + 1;
                t.jpeg <- text "data" shot;
                Lwt_condition.broadcast t.changed ()
            | Ok _ | Error _ -> ())
          (send run "Page.captureScreenshot" (`Assoc [ ("format", `String "jpeg"); ("quality", `Int 70) ]))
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
        let* told = Lwt.pick [ heard run first; Lwt.map Result.ok (Lwt_unix.sleep 1.) ] in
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
       let* () = match t.telling with Told -> Lwt.return_unit | Telling -> Lwt.pick [ Lwt_condition.wait t.told; Lwt_unix.sleep 3. ] in
       Lwt.map (Result.map (function `String text -> text | _ -> "")) (evaluate run selected))
  in
  match (take, read) with
  | _, Error problem -> Lwt.return_error problem
  | Take_copy, Ok text | Take_cut, Ok ("" as text) -> Lwt.return_ok (Protocol.Browser_copied { text })
  | Take_cut, Ok text -> Lwt.map (Result.map (fun () -> Protocol.Browser_copied { text })) (input t ~by (Input_key { key = "Delete" }))

let went t ~by (go : Protocol.browser_go) =
  problem "go"
    (let*! run = running t in
     let stepped by_ said =
       let*! history = send run "Page.getNavigationHistory" (`Assoc []) in
       let at = int_of_float (number "currentIndex" history) + by_ in
       match List.nth_opt (match member "entries" history with `List entries -> entries | _ -> []) at with
       | None -> Lwt.return_ok ()
       | Some entry ->
           takes t ~by said `When_taken;
           Lwt.map (Result.map ignore) (send run "Page.navigateToHistoryEntry" (`Assoc [ ("entryId", member "id" entry) ]))
     in
     match go with
     | Go_back -> stepped (-1) "went back"
     | Go_forward -> stepped 1 "went forward"
     | Go_reload ->
         takes t ~by "reloaded the page" `When_taken;
         Lwt.map (Result.map ignore) (send run "Page.reload" (`Assoc [])))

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
       (List.filter_map
          (fun json ->
            match member "path" json with
            | `List steps -> Some { Region.path = List.filter_map (function `Int step -> Some step | _ -> None) steps; box = box_of (member "box" json) }
            | _ -> None)
          (match elements with `List elements -> elements | _ -> [])))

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
        pointed (match hit with `Assoc _ -> Some { Protocol.box = box_of (member "box" hit); tag = text "tag" hit } | _ -> None)
    | Aim_banding { box } ->
        let*! run = running t in
        let*! taken = banded run box in
        pointed (Some { box; tag = region_tag (List.length taken) box }))

let pick t ~(by : Protocol.steerer) (at : Protocol.browser_at) =
  let crop run (box : Protocol.browser_box) =
    let*! scroll = evaluate run "({x: scrollX, y: scrollY})" in
    let left = Float.max 0. (box.x -. 8.) and top = Float.max 0. (box.y -. 8.) in
    let right = Float.min (float_of_int t.viewport.width) (box.x +. box.width +. 8.) and bottom = Float.min (float_of_int t.viewport.height) (box.y +. box.height +. 8.) in
    let*! shot =
      send run "Page.captureScreenshot"
        (`Assoc
          [
            ("format", `String "png");
            ( "clip",
              `Assoc
                [
                  ("x", `Float (left +. number "x" scroll));
                  ("y", `Float (top +. number "y" scroll));
                  ("width", `Float (Float.max 1. (right -. left)));
                  ("height", `Float (Float.max 1. (bottom -. top)));
                  ("scale", `Float 1.);
                ] );
          ])
    in
    Lwt.return_ok (text "data" shot) in
  problem "pick"
    (let*! run = running t in
     let*! tree = probe run "skeleton()" in
     let selector path = Option.value ~default:"" (Option.bind (Selector.of_json tree) (fun root -> Selector.make root path)) in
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
     let*! cookies = Lwt.map (Result.map_error Cdp.explained) (Cdp.send run.cdp Browser_itself "Storage.getCookies" (`Assoc [])) in
     let domains =
       List.map
         (fun cookie -> let domain = text "domain" cookie in if String.starts_with ~prefix:"." domain then String.sub domain 1 (String.length domain - 1) else domain)
         (match member "cookies" cookies with `List cookies -> cookies | _ -> [])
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
         (fun scheme -> Lwt.map ignore (Cdp.send run.cdp Browser_itself "Storage.clearDataForOrigin" (`Assoc [ ("origin", `String (scheme ^ origin)); ("storageTypes", `String "all") ])))
         [ "http://"; "https://" ]
     in
     match origin with
     | Some origin ->
         let* () = cleared origin in
         Lwt.return_ok ()
     | None ->
         let*! sites = logs t |> Lwt.map (Result.map_error (fun _ -> "the browser's sites could not be read")) in
         let* () = match sites with Protocol.Browser_logged { sites; _ } -> Lwt_list.iter_s (fun (site : Protocol.browser_site) -> cleared site.origin) sites | _ -> Lwt.return_unit in
         let*! _ = Lwt.map (Result.map_error Cdp.explained) (Cdp.send run.cdp Browser_itself "Storage.clearCookies" (`Assoc [])) in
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
                let fields =
                  [ ("pin", `Int number); ("by", `String by.name); ("page", `String pick.url); ("element", `String pick.tag) ]
                  @ List.concat_map
                      (function
                        | Protocol.Part_selector -> [ ("selector", `String pick.selector) ]
                        | Part_html -> [ ("html", `String pick.html) ]
                        | Part_styles -> [ ("styles", `String pick.styles) ]
                        | Part_source -> Option.fold ~none:[] ~some:(fun source -> [ ("source", `String source) ]) pick.source
                        | Part_crop -> [])
                      parts
                  @ match words with "" -> [] | words -> [ ("words", `String words) ]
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
                  { Protocol.name = Printf.sprintf "pin-%d.json" number; media = "application/vnd.teaide.pin+json"; data = Base64.encode_string (Yojson.Safe.to_string (`Assoc fields)) }
                  :: Option.fold ~none:[] ~some:(fun _ -> [ crop_upload ]) kept )))

let resolve t ~(by : Protocol.pin_resolver) number =
  match List.find_opt (fun ((pin : Protocol.page_pin), _) -> pin.pin = number) t.pins with
  | None -> Error (failed "resolve" (Printf.sprintf "there is no pin %d" number))
  | Some (_, Some _) -> Error (failed "resolve" (Printf.sprintf "pin %d is resolved already" number))
  | Some (pin, None) -> (
      match by with
      | Resolved_by_person { by = who } when who.person <> pin.by.person ->
          Error (failed "resolve" (Printf.sprintf "only %s, who pinned it, or the agent fixing it resolves pin %d" pin.by.name number))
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
            let* () = Lwt.pick [ Lwt_condition.wait t.handed; Lwt_unix.sleep 5. ] in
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
  let*! tree = send run "Accessibility.getFullAXTree" (`Assoc []) in
  let nodes = match member "nodes" tree with `List nodes -> nodes | _ -> [] in
  let by_id = Hashtbl.create (List.length nodes) in
  List.iter (fun node -> Hashtbl.replace by_id (text "nodeId" node) node) nodes;
  let value key node = match member "value" (member key node) with `String said -> said | `Null -> "" | other -> Yojson.Safe.to_string other in
  let quiet = [ "generic"; "none"; "paragraph"; "group" ] in
  let rec lines depth above node =
    let role = value "role" node and name = String.trim (value "name" node) in
    let children depth above =
      List.concat_map
        (fun id -> Option.fold ~none:[] ~some:(lines depth above) (Hashtbl.find_opt by_id (match id with `String id -> id | _ -> "")))
        (match member "childIds" node with `List ids -> ids | _ -> [])
    in
    match ((match member "ignored" node with `Bool true -> `Hidden | _ -> `Kept), role, name) with
    | _, ("InlineTextBox" | "LineBreak"), _ -> []
    | `Kept, "StaticText", "" -> []
    | `Kept, "StaticText", said when said = above -> []
    | `Kept, "StaticText", said -> [ (depth, Printf.sprintf "- text %S" said, None) ]
    | `Kept, role, "" when List.mem role quiet -> children depth above
    | `Kept, role, name ->
        let reference = match member "backendDOMNodeId" node with `Int id -> Some (id, name) | _ -> None in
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
      let node = `Assoc [ ("backendNodeId", `Int id) ] in
      let*! _ = send run "DOM.scrollIntoViewIfNeeded" node in
      let*! model = send run "DOM.getBoxModel" node in
      let quad = match member "content" (member "model" model) with `List corners -> List.map (function `Int n -> float_of_int n | `Float n -> n | _ -> 0.) corners | _ -> [] in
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
  let* () = Lwt_unix.sleep 0.3 in
  Lwt.return_ok { step = "Clicked " ^ name; url = t.url; output = "" }

let agent_type t ~agent aim ~text:typed ~submit =
  let*! run = acting t ~agent in
  let*! point, name = aimed t run aim in
  let*! () = clicked run point in
  let*! _ = send run "Input.insertText" (`Assoc [ ("text", `String typed) ]) in
  let*! () = match submit with `Submit -> pressed_key run "Enter" | `Stay -> Lwt.return_ok () in
  let* () = Lwt_unix.sleep 0.3 in
  let quoted = match String.length typed > 40 with true -> String.sub typed 0 39 ^ "…" | false -> typed in
  Lwt.return_ok { step = Printf.sprintf "Typed “%s” into %s" quoted name; url = t.url; output = "" }

let agent_screenshot t ~agent =
  let*! run = acting t ~agent in
  let*! shot = send run "Page.captureScreenshot" (`Assoc [ ("format", `String "jpeg"); ("quality", `Int 70) ]) in
  Lwt.return_ok ({ step = "Looked at the page"; url = t.url; output = t.title }, text "data" shot)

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
