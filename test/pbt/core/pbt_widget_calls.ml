open QCheck2

(** Whether text from outside, a GitHub issue the widget read, steers the call. *)
type steering = Inside | Outside

(** One call a widget makes: what the tool does, which side answers it, its integration and command, what steers it,
    and how the person answers if asked. *)
type call = {
  access : Integration.Client.access;
  side : [ `Demo | `Live ];
  integration : string;
  command : string;
  steering : steering;
  answer : Protocol.grant;
}

let call =
  Gen.(
    map
      (fun ((access, side), (integration, command), (steering, answer)) -> { access; side; integration; command; steering; answer })
      (triple
         (pair (oneof_list [ Integration.Client.Reads; Changes; Changes ]) (oneof_list [ `Demo; `Live ]))
         (pair (oneof_list [ "terminal"; "slack" ]) (oneof_list [ "sqlite3 -readonly shop.db .tables"; "ls"; "rm -rf build" ]))
         (pair (oneof_list [ Inside; Inside; Outside ]) (oneof_list [ Protocol.Once; Always; Deny ]))))

let print call =
  Printf.sprintf "%s %s %s %S %s %s"
    (match call.access with Reads -> "reads" | Changes -> "changes")
    (match call.side with `Demo -> "demo" | `Live -> "live")
    call.integration call.command
    (match call.steering with Inside -> "inside" | Outside -> "steered by github")
    (match call.answer with Once -> "once" | Always -> "always" | Deny -> "deny")

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "no integration call from a widget that changes something skips the person's yes or the journal; a read runs at once; one \
           steered by text from outside is never answered from Always, and its Always frees nothing"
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
                 let sources = match call.steering with Inside -> [ Value.File "shop.db" ] | Outside -> [ Value.Driver "github.get_issue"; Value.File "shop.db" ] in
                 let pending = Widgets.Host.called log ~session widget ~asked:(Consent.steering ~untrusted:[ "github"; "api.Github" ] sources) bound in
                 let asked =
                   List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; steered; _ } -> Some (consent, steered) | _ -> None) (Log.since log from)
                 in
                 List.iter (fun (consent, _) -> ignore (Log.append log ~session (Consent_answered { consent; grant = call.answer; by = None }))) asked;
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
                 let granted = match call.steering with Inside -> List.mem (key call) always | Outside -> false in
                 let verdict =
                   match (call.steering, asked) with
                   | Outside, (_, Some { Protocol.by }) :: _ when not (List.mem "github.get_issue" by) -> Error "the card does not name what steered it"
                   | Outside, (_, None) :: _ -> Error "a steered call was asked as a plain one"
                   | Inside, (_, Some _) :: _ -> Error "a plain call was asked as a steered one"
                   | (Inside | Outside), _ ->
                   match (call.access, granted, asked, call.answer, !ran, journaled) with
                   | Reads, _, [], _, Some _, [] -> Ok ()
                   | Reads, _, _, _, _, _ -> Error "a read asked, was journaled or did not run"
                   | Changes, true, [], _, Some at, [ seq ] when seq <= at -> Ok ()
                   | Changes, false, [ _ ], (Once | Always), Some at, [ seq ] when seq <= at -> Ok ()
                   | Changes, false, [ _ ], Deny, None, [] -> Ok ()
                   | Changes, _, _, _, _, _ -> Error "a change ran without the person's yes, or without its journal entry before it"
                 in
                 let always = match (call.access, granted, call.answer, call.steering) with Changes, false, Always, Inside -> key call :: always | _ -> always in
                 (always, fine && Result.fold ~ok:(fun () -> true) ~error:(fun report -> Test.fail_reportf "%s: %s" (print call) report) verdict))
               ([], true) calls));
      Test.make ~name:"a consent card says a call only reads only for a known read-only command with no shell metacharacter outside quotes"
        ~count:(Pbt.count 400)
        ~print:(fun (command, _) -> command)
        Gen.(
          let sql = string_size ~gen:(oneof_list [ 'a'; 'Z'; ' '; ';'; '\''; ','; '*'; '='; '1'; '|'; '>' ]) (int_range 0 30) in
          let tail = oneof_list [ "; rm -rf ~"; " > out.txt"; " | tee f"; " && touch x"; " $(id)"; " `id`" ] in
          oneof
            [
              map2 (fun path query -> (Printf.sprintf "sqlite3 -readonly %s \"select %s\"" path query, Protocol.Call_reads)) (oneof_list [ "/tmp/shop.db"; "shop.db" ]) sql;
              map (fun reads -> (reads, Protocol.Call_reads)) (oneof_list [ "sqlite3 -readonly shop.db .tables"; "ls -la"; "git log --oneline"; "git status" ]);
              map2
                (fun base tail -> (base ^ tail, Protocol.Call_changes))
                (oneof_list [ "sqlite3 -readonly shop.db .tables"; "ls -la"; "git log --oneline"; "sqlite3 shop.db .tables"; "sqlite3 -readonly x.db .shell rm a"; "rm -rf build" ])
                (oneof [ tail; pure "" ])
              |> map (fun (command, reach) ->
                     match List.mem command [ "sqlite3 -readonly shop.db .tables"; "ls -la"; "git log --oneline" ] with true -> (command, Protocol.Call_reads) | false -> (command, reach));
            ])
        (fun (command, expected) ->
          let reach = Consent.reach (Integration_call { integration = "terminal"; tool = "runCommand"; arguments = `Assoc [ ("command", `String command) ] }) in
          reach = expected || Test.fail_reportf "said %s" (match reach with Call_reads -> "reads" | Call_changes -> "changes"));
      Test.make
        ~name:
          "D85: a read-only sqlite3 with its query in a quoted here-document only reads, as run 3's SqliteTables runs it; a \
           here-document that expands, runs on after its end, holds a dot command that writes or feeds a tool that writes \
           changes something"
        ~count:(Pbt.count 400)
        ~print:(fun (command, _) -> command)
        Gen.(
          let flags = map (String.concat " ") (shuffle_list [ "-batch"; "-noheader"; "-tabs"; "-separator ','"; "-json" ]) in
          let query = oneof_list [ "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name;"; ".tables"; ".schema orders"; "select count(*) from \"orders\";"; "" ] in
          let body = map (String.concat "\n") (list_size (int_range 0 3) query) in
          let reads =
            map3
              (fun flags path body -> (Printf.sprintf "sqlite3 -readonly %s '%s' <<'SQL'\n%s\nSQL" flags path body, Protocol.Call_reads))
              flags (oneof_list [ "/tmp/run3/shop.db"; "./shop.db"; "shop.db" ]) body
          in
          let broken =
            map2
              (fun body (opening, closing) -> (Printf.sprintf "sqlite3 -readonly shop.db %s\n%s\n%s" opening body closing, Protocol.Call_changes))
              body
              (oneof_list
                 [
                   ("<<SQL", "SQL");
                   ("<<\"SQL\" | tee out", "SQL");
                   ("<<'SQL'", "SQL\nrm -rf ~");
                   ("<<'SQL'", "SQ");
                   ("<<-'SQL'", "SQL");
                   ("<<<'SQL'", "SQL");
                   ("<<'S$Q'", "S$Q");
                   ("<<'SQL'", "SQL; touch x");
                 ])
          in
          let writes =
            map2
              (fun body line -> (Printf.sprintf "sqlite3 -readonly shop.db <<'SQL'\n%s\n%s\nSQL" body line, Protocol.Call_changes))
              body (oneof_list [ ".output out.txt"; ".shell rm a"; ".once x"; "SELECT writefile('/tmp/x', 'y');"; "VACUUM INTO '/tmp/copy.db';"; ".import a.csv t" ])
          in
          let tools =
            map
              (fun (head, expected) -> (head ^ " <<'SQL'\nSELECT 1;\nSQL", expected))
              (oneof_list
                 [ ("sqlite3 shop.db", Protocol.Call_changes); ("sqlite3 -readonly -cmd '.shell id' shop.db", Call_changes); ("rm -rf build", Call_changes); ("cat", Call_reads); ("wc -l", Call_reads) ])
          in
          oneof [ reads; broken; writes; tools ])
        (fun (command, expected) ->
          let reach = Consent.reach (Integration_call { integration = "terminal"; tool = "runCommand"; arguments = `Assoc [ ("command", `String command) ] }) in
          reach = expected || Test.fail_reportf "said %s" (match reach with Call_reads -> "reads" | Call_changes -> "changes"));
    ]
