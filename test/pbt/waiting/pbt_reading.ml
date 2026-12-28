(* What the sources answer, read by the running service: each new thing is told of once, though a read fails between,
   and every text cut short stays text. *)
open QCheck2

(** One read of a source: the issues it lists by number, or a failure. *)
type round = Lists of int list | Fails

let shown = function Lists issues -> Print.(list int) issues | Fails -> "fails"

let issue ?(title = "A thing") ?(description = "") number : Yojson.Safe.t =
  `Assoc
    [
      ("identifier", `String (Printf.sprintf "A-%d" number));
      ("title", `String title);
      ("description", `String description);
      ("statusType", `String "started");
      ("updatedAt", `String (Printf.sprintf "2026-12-01T00:00:%02dZ" number));
    ]

(** Runs the service over these answers of Linear and gives what it told after each, with the service. *)
let run answers =
  let project = Pbt.temp_dir "teaide-pbt-reading" in
  let hub = Integration.Hub.start ~project ~path:[] in
  let left = ref answers and told = ref [] in
  let tool : Integration.Client.tool = { name = "list_issues"; about = "Issues."; access = Reads; schema = `Assoc [ ("type", `String "object") ]; answer = None } in
  let answered _ =
    match !left with
    | [] -> fst (Lwt.wait ())
    | next :: rest ->
        left := rest;
        Lwt.return (Option.to_result ~none:(`String "down") (Option.map (fun issues -> `Assoc [ ("issues", `List issues) ]) next))
  in
  (match
     Integration.Hub.host hub ~name:"linear" ~title:"Linear" ~category:"Test" ~changed:(fun () -> fst (Lwt.wait ()))
       [ Integration.Hub.served tool ~touches:(Fun.const Integration.Touch.Nothing) answered ]
   with
  | Ok () -> ()
  | Error (`Hub _) -> failwith "Linear is not hosted");
  let service = Waiting.Service.create ~hub ~project in
  let all, finished = Lwt.wait () in
  let arrived items =
    told := List.map (fun (item : Protocol.waiting_item) -> item.key) items :: !told;
    if List.length !told = List.length answers then Lwt.wakeup_later finished ();
    Lwt.return_unit
  in
  Lwt_main.run (Lwt.pick [ all; Waiting.Service.run service ~arrived; Lwt.bind (Lwt_unix.sleep 20.) (fun () -> Test.fail_report "the service stands still") ]);
  (List.rev !told, service)

let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Pbt.temp_dir "teaide-pbt-reading-config");
  Unix.putenv "TEAIDE_WAITING_EVERY" "0.001";
  Pbt.run
    [
      Test.make ~name:"every new thing is told of once, when it is first read, though a read before it failed; the first read tells nothing" ~count:(Pbt.count 30)
        ~print:Print.(list shown)
        Gen.(list_size (int_range 1 8) (oneof_weighted [ (3, map (fun issues -> Lists (List.sort_uniq compare issues)) (list_size (int_range 0 4) (int_range 1 9))); (1, pure Fails) ]))
        (fun rounds ->
          let told, _ = run (List.map (function Lists issues -> Some (List.map issue issues) | Fails -> None) rounds) in
          let _, wanted =
            List.fold_left
              (fun (known, wanted) round ->
                match (round, known) with
                | Fails, _ -> (known, [] :: wanted)
                | Lists issues, None -> (Some issues, [] :: wanted)
                | Lists issues, Some known -> (Some issues, List.filter (fun issue -> not (List.mem issue known)) issues :: wanted))
              (None, []) rounds
          in
          let wanted = List.rev_map (List.map (Printf.sprintf "linear:A-%d")) wanted in
          List.map (List.sort compare) told = wanted || Test.fail_reportf "told %s, not %s" (Print.(list (list string)) told) (Print.(list (list string)) wanted));
      Test.make ~name:"an item given to a chat is text throughout, its name and its detail cut on whole characters" ~count:(Pbt.count 30) ~print:Print.(pair string string)
        Gen.(pair (map (String.concat "") (list_size (int_range 1 60) (oneof_list [ "a"; "é"; "中"; "😀" ]))) (map (String.concat "") (list_size (int_range 1 200) (oneof_list [ "a"; "é"; "中"; "😀" ]))))
        (fun (title, description) ->
          let _, service = run [ Some [ issue ~title ~description 1 ] ] in
          match Lwt_main.run (Waiting.Service.attached service "linear:A-1") with
          | Error why -> Test.fail_report why
          | Ok (upload, _) ->
              (String.is_valid_utf_8 upload.name || Test.fail_reportf "its name is %S" upload.name)
              && (String.is_valid_utf_8 (Base64.decode_exn upload.data) || Test.fail_report "its detail is no text"));
    ]
