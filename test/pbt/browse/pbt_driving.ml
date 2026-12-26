open QCheck2

(** What someone does to the shared browser. *)
type deed =
  | Click of int  (** A person presses on the page. *)
  | Scroll of int
  | Typed of int
  | Unknown_key of int  (** A key the browser is not told about. *)
  | Hand_back of int
  | Agent_reads of int

(** Who drives, as the model of the tests has it. *)
type driver = Nobody | Person of int | Agent of int

let people = [| { Protocol.person = "p1"; name = "Ada" }; { person = "p2"; name = "Grace" } |]
let agents = [| "claude"; "codex" |]

let opened past =
  let journal = ref [] in
  let folder = Pbt.temp_dir "teaide-pbt-browse" in
  (Browse.Page.create ~profile:(Filename.concat folder "profile") ~console:(Filename.concat folder "console.log") ~journal:(fun body -> journal := body :: !journal) ~past, journal)

let unit_test name check = Test.make ~name ~count:1 Gen.unit (fun () -> check ())

let () =
  Unix.putenv "TEAIDE_CHROME" (Filename.concat (Sys.getcwd ()) "fake_chrome.exe");
  let pin number who : Protocol.page_pin =
    {
      pin = number;
      by = people.(who);
      session = Goal_session { goal = Goal_id "g1" };
      url = "http://127.0.0.1:3000/";
      target = Browser_element { node = number };
      selector = "button#save";
      tag = "button";
      box = { x = 0.; y = 0.; width = 10.; height = 10. };
      words = "too big";
      parts = [];
      source = None;
      crop = "";
    }
  in
  Pbt.run
    [
      Test.make
        ~name:
          "driving: a person's click takes the browser, their scroll or typing takes it only from someone else, an agent waits while a person drives, and handing back gives it to the last agent"
        ~count:(Pbt.count 60)
        ~print:
          Print.(
            list (function
              | Click who -> Printf.sprintf "%s clicks" people.(who).name
              | Scroll who -> Printf.sprintf "%s scrolls" people.(who).name
              | Typed who -> Printf.sprintf "%s types" people.(who).name
              | Unknown_key who -> Printf.sprintf "%s presses F13" people.(who).name
              | Hand_back who -> Printf.sprintf "%s hands back" people.(who).name
              | Agent_reads which -> Printf.sprintf "%s reads" agents.(which)))
        Gen.(
          let who = int_range 0 1 in
          list_size (int_range 1 12)
            (oneof_weighted
               [
                 (3, map (fun who -> Click who) who);
                 (2, map (fun who -> Scroll who) who);
                 (2, map (fun who -> Typed who) who);
                 (1, map (fun who -> Unknown_key who) who);
                 (2, map (fun who -> Hand_back who) who);
                 (3, map (fun which -> Agent_reads which) who);
               ]))
        (fun deeds ->
          let page, journal = opened [] in
          let told = function
            | Nobody -> Protocol.Nobody_drives
            | Person who -> Person_drives { by = people.(who) }
            | Agent which -> Agent_drives { agent = agents.(which) }
          in
          let handed last = Option.fold ~none:Nobody ~some:(fun which -> Agent which) last in
          let given who input = Result.is_ok (Lwt_main.run (Browse.Page.input page ~by:people.(who) input)) in
          let taken who driver expected = match driver with Person held when held = who -> (driver, expected) | Nobody | Agent _ | Person _ -> (Person who, told (Person who) :: expected) in
          let _, _, expected, kept =
            List.fold_left
              (fun (driver, last, expected, kept) deed ->
                match deed with
                | Click who ->
                    let done_ = given who (Input_down { x = 5.; y = 5. }) in
                    (Person who, last, told (Person who) :: expected, kept && done_)
                | Scroll who ->
                    let done_ = given who (Input_wheel { x = 5.; y = 5.; dx = 0.; dy = 40. }) in
                    let driver, expected = taken who driver expected in
                    (driver, last, expected, kept && done_)
                | Typed who ->
                    let done_ = given who (Input_text { text = "hi" }) in
                    let driver, expected = taken who driver expected in
                    (driver, last, expected, kept && done_)
                | Unknown_key who -> (driver, last, expected, kept && given who (Input_key { key = "F13" }))
                | Hand_back who -> (
                    Browse.Page.hand_back page ~by:people.(who);
                    match driver with Agent _ -> (driver, last, expected, kept) | Nobody | Person _ -> (handed last, last, told (handed last) :: expected, kept))
                | Agent_reads which ->
                    let reading = Browse.Page.agent_read page ~agent:agents.(which) in
                    let driver, expected, waited =
                      match driver with
                      | Person who ->
                          let before = List.length !journal in
                          Lwt_main.run (Lwt_unix.sleep 0.02);
                          let waited = Lwt.state reading = Sleep && List.length !journal = before in
                          Browse.Page.hand_back page ~by:people.(who);
                          (handed last, told (handed last) :: expected, waited)
                      | Nobody | Agent _ -> (driver, expected, true)
                    in
                    let done_ = Result.is_ok (Lwt_main.run reading) in
                    let expected = match driver with Agent held when held = which -> expected | Nobody | Agent _ | Person _ -> told (Agent which) :: expected in
                    (Agent which, Some which, expected, kept && waited && done_))
              (Nobody, None, [], true) deeds
          in
          let drivers = List.rev (List.filter_map (function Protocol.Browser_driven { driver; _ } -> Some driver | _ -> None) !journal) in
          (kept || Test.fail_report "an action failed, or an agent did not wait")
          && (drivers = List.rev expected || Test.fail_reportf "journal: %d drivers, expected %d" (List.length drivers) (List.length expected)));
      Test.make ~name:"pins: a person resolves only their own pin and an agent any, each once, and the journal read back keeps which are open" ~count:(Pbt.count 300)
        ~print:(fun (pinned, attempts) ->
          let said = function Protocol.Resolved_by_person { by } -> by.name | Resolved_by_agent { agent } -> agent in
          String.concat "; " (List.mapi (fun at (who, resolved) -> Printf.sprintf "pin %d by %s%s" (at + 1) people.(who).name (Option.fold ~none:"" ~some:(fun by -> ", resolved by " ^ said by) resolved)) pinned)
          ^ " then "
          ^ String.concat "; " (List.map (fun (by, number) -> Printf.sprintf "%s resolves %d" (said by) number) attempts))
        Gen.(
          let resolver =
            oneof
              [
                map (fun who -> Protocol.Resolved_by_person { by = people.(who) }) (int_range 0 1);
                map (fun which -> Protocol.Resolved_by_agent { agent = agents.(which) }) (int_range 0 1);
              ]
          in
          pair (list_size (int_range 0 6) (pair (int_range 0 1) (option resolver))) (list_size (int_range 0 10) (pair resolver (int_range 0 7))))
        (fun (pinned, attempts) ->
          let past =
            List.concat
              (List.mapi
                 (fun at (who, resolved) ->
                   Protocol.Browser_pinned { pin = pin (at + 1) who } :: Option.fold ~none:[] ~some:(fun by -> [ Protocol.Browser_pin_resolved { pin = at + 1; by } ]) resolved)
                 pinned)
          in
          let page, journal = opened past in
          let pinner number = Option.map (fun (who, _) -> people.(who).person) (List.nth_opt pinned (number - 1)) in
          let open_pins = List.filter_map (fun (number, resolved) -> Option.fold ~none:(Some number) ~some:(fun _ -> None) resolved) (List.mapi (fun at (_, resolved) -> (at + 1, resolved)) pinned) in
          let still, held =
            List.fold_left
              (fun (still, held) (by, number) ->
                let allowed = List.mem number still && match by with Protocol.Resolved_by_agent _ -> true | Resolved_by_person { by } -> pinner number = Some by.person in
                match (Browse.Page.resolve page ~by number, allowed) with
                | Ok (), true -> (List.filter (( <> ) number) still, held)
                | Error _, false -> (still, held)
                | Ok (), false | Error _, true -> (still, false))
              (open_pins, true) attempts
          in
          let numbers shown = List.map (fun (pin : Protocol.page_pin) -> pin.pin) (Browse.Page.pins shown) in
          let reread, _ = opened (past @ List.rev !journal) in
          held && numbers page = still && numbers reread = still && Browse.Page.pinned reread = Browse.Page.pinned page);
      unit_test "pins: resolving names who may, when it may not" (fun () ->
          let page, _ = opened [ Protocol.Browser_pinned { pin = pin 1 0 } ] in
          match Browse.Page.resolve page ~by:(Resolved_by_person { by = people.(1) }) 1 with
          | Error report -> String.starts_with ~prefix:"only Ada, who pinned it," report
          | Ok () -> false);
      unit_test "looking: a picture Chrome refuses while the page changes comes with the next look" (fun () ->
          let page, _ = opened [] in
          let looked after = Lwt_main.run (Browse.Page.look page ~by:people.(0) ~after) in
          match Lwt_main.run (Browse.Page.agent_open page ~agent:agents.(0) "http://127.0.0.1:3000/") with
          | Error _ -> false
          | Ok _ -> (
              match (looked 0, looked 0) with
              | Ok (Browser_frame { image = None; _ }), Ok (Browser_frame { image = Some _; _ }) -> true
              | _ -> false));
      unit_test "driving: handing back while nobody drives leaves nobody driving" (fun () ->
          let page, journal = opened [] in
          Browse.Page.hand_back page ~by:people.(0);
          match !journal with [ Protocol.Browser_driven { driver = Nobody_drives; _ } ] -> true | _ -> false);
    ]
