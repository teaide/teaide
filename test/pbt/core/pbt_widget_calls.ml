open QCheck2

(** One call a widget makes: what the tool does, which side answers it, its integration and command, and how the person
    answers if asked. *)
type call = { access : Integration.Client.access; side : [ `Demo | `Live ]; integration : string; command : string; answer : Protocol.grant }

let call =
  Gen.(
    map
      (fun ((access, side), (integration, command), answer) -> { access; side; integration; command; answer })
      (triple
         (pair (oneof_list [ Integration.Client.Reads; Changes; Changes ]) (oneof_list [ `Demo; `Live ]))
         (pair (oneof_list [ "terminal"; "slack" ]) (oneof_list [ "sqlite3 -readonly shop.db .tables"; "ls"; "rm -rf build" ]))
         (oneof_list [ Protocol.Once; Always; Deny ])))

let print call =
  Printf.sprintf "%s %s %s %S %s"
    (match call.access with Reads -> "reads" | Changes -> "changes")
    (match call.side with `Demo -> "demo" | `Live -> "live")
    call.integration call.command
    (match call.answer with Once -> "once" | Always -> "always" | Deny -> "deny")

let () =
  Pbt.run
    [
      Test.make ~name:"no integration call from a widget that changes something skips the person's yes or the journal; a read runs at once"
        ~count:(Pbt.count 200) ~print:Print.(list print)
        Gen.(list_size (int_range 1 12) call)
        (fun calls ->
          let dir = Filename.temp_dir "teaide-pbt-widget-calls" "" in
          let log = Result.get_ok (Log.open_ ~dir) in
          let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "ShopTables" in
          let key call = match call.integration with "terminal" -> (call.integration, call.command) | _ -> (call.integration, "") in
          snd
            (List.fold_left
               (fun (always, fine) call ->
                 let from = Log.last log and ran = ref None in
                 let arguments = `Assoc [ ("command", `String call.command) ] in
                 let bound : Integration.Hub.bound =
                   {
                     integration = call.integration;
                     tool = "run_command";
                     arguments;
                     access = call.access;
                     side = call.side;
                     answered_by = `Core;
                     run =
                       (fun () ->
                         ran := Some (Log.last log);
                         Lwt.return_ok Value.V_unit);
                   }
                 in
                 let pending = Widgets.Host.called log ~session widget bound in
                 let asked =
                   List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> Some consent | _ -> None) (Log.since log from)
                 in
                 List.iter (fun consent -> ignore (Log.append log ~session (Consent_answered { consent; grant = call.answer }))) asked;
                 let _ = Lwt_main.run pending in
                 let journaled =
                   List.filter_map
                     (fun (event : Protocol.event) ->
                       match event.body with
                       | Integration_called { asker = For_widget known; call = Integration_call { integration; arguments = said; _ } }
                         when known = widget && integration = call.integration && said = arguments ->
                           Some event.seq
                       | _ -> None)
                     (Log.since log from)
                 in
                 let granted = List.mem (key call) always in
                 let verdict =
                   match (call.access, granted, asked, call.answer, !ran, journaled) with
                   | Reads, _, [], _, Some _, [] -> Ok ()
                   | Reads, _, _, _, _, _ -> Error "a read asked, was journaled or did not run"
                   | Changes, true, [], _, Some at, [ seq ] when seq <= at -> Ok ()
                   | Changes, false, [ _ ], (Once | Always), Some at, [ seq ] when seq <= at -> Ok ()
                   | Changes, false, [ _ ], Deny, None, [] -> Ok ()
                   | Changes, _, _, _, _, _ -> Error "a change ran without the person's yes, or without its journal entry before it"
                 in
                 let always = match (call.access, granted, call.answer) with Changes, false, Always -> key call :: always | _ -> always in
                 (always, fine && Result.fold ~ok:(fun () -> true) ~error:(fun report -> Test.fail_reportf "%s: %s" (print call) report) verdict))
               ([], true) calls));
    ]
