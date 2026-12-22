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
    (match call.answer with Once -> "once" | Always -> "always" | Deny -> "deny" | Grant_revoked -> "revoked")

let held = ref None

let opened dir =
  Option.iter Log.close !held;
  let log = Result.get_ok (Log.open_ ~dir) in
  held := Some log;
  log

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "no integration call from a widget that changes something skips the person's yes or the journal; a read runs at once; one \
           steered by text from outside is never answered from Always, and its Always frees nothing; a shell command is answered \
           from Always for its read-only program or the same command only (D112 amended)"
        ~count:(Pbt.count 200) ~print:Print.(list print)
        Gen.(list_size (int_range 1 12) call)
        (fun calls ->
          let dir = Pbt.temp_dir "teaide-pbt-widget-calls" in
          let log = opened dir in
          let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "ShopTables" in
          let key call = match call.integration with "terminal" -> Some ("terminal " ^ call.command) | _ -> Some call.integration in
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
                     touches = Script call.command;
                     run =
                       (fun () ->
                         ran := Some (Log.last log);
                         Lwt.return_ok Value.V_unit);
                   }
                 in
                 let sources = match call.steering with Inside -> [ Value.File "shop.db" ] | Outside -> [ Value.Driver "github.get_issue"; Value.File "shop.db" ] in
                 let pending = Widgets.Host.called log ~session { widget; title = "Shop tables"; provenance = Foreign; cause = Unattended } ~wording:From_call ~asked:(Consent.steering ~untrusted:[ Handler.Answers "github"; Answers "api.Github" ] sources) bound in
                 let asked =
                   List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; steered; _ } -> Some (consent, steered) | _ -> None) (Log.since log from)
                 in
                 List.iter (fun (consent, _) -> ignore (Log.append log ~session (Consent_answered { consent; grant = call.answer; by = None }))) asked;
                 let _ = Lwt_main.run pending in
                 let journaled =
                   List.filter_map
                     (fun (event : Protocol.event) ->
                       match event.body with
                       | Integration_called { asker = For_widget known; call = Integration_call { integration; arguments = said; _ }; by = None }
                         when known = widget && integration = call.integration && said = arguments ->
                           Some event.seq
                       | _ -> None)
                     (Log.since log from)
                 in
                 let granted = match call.steering with Inside -> Option.fold ~none:false ~some:(fun key -> List.mem key always) (key call) | Outside -> false in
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
                 let always = match (call.access, granted, call.answer, call.steering) with Changes, false, Always, Inside -> Option.to_list (key call) @ always | _ -> always in
                 (always, fine && Result.fold ~ok:(fun () -> true) ~error:(fun report -> Test.fail_reportf "%s: %s" (print call) report) verdict))
               ([], true) calls));
      Test.make
        ~name:
          "a widget's identical questions share one open card; answering it settles exactly the calls that asked it, and a \
           different call waiting behind it is never lost"
        ~count:(Pbt.count 100)
        ~print:
          Print.(
            list (function `Press nth -> Printf.sprintf "press %d" nth | `Answer (nth, grant) -> Printf.sprintf "answer card %d %s" nth (match grant with Protocol.Once -> "once" | Always -> "always" | Deny -> "deny" | Grant_revoked -> "revoked")))
        Gen.(
          list_size (int_range 1 24)
            (oneof_weighted [ (3, map (fun nth -> `Press nth) (int_range 0 2)); (2, map2 (fun nth grant -> `Answer (nth, grant)) (int_range 0 2) (oneof_list [ Protocol.Once; Deny ])) ]))
        (fun steps ->
          let log = opened (Pbt.temp_dir "teaide-pbt-twins") in
          let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "Devices" in
          let questions =
            [| "sign this computer in to your TeaIDE account as Gleb"; "remove the device d_1 from your TeaIDE account"; "remove the device d_2 from your TeaIDE account" |]
          in
          let cards () =
            let events = Log.since log 0 in
            let answered = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_answered { consent; _ } -> Some consent | _ -> None) events in
            List.filter_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Consent_asked { consent; call = Teagent_question { question }; _ } when not (List.mem consent answered) -> Some (consent, question)
                | _ -> None)
              events
          in
          let pending calls = List.filter (fun (_, call) -> Lwt.state call = Lwt.Sleep) calls in
          let fair calls =
            let open_ = cards () in
            List.length (List.sort_uniq compare (List.map snd open_)) = List.length open_
            && List.for_all (fun (nth, _) -> List.exists (fun (_, question) -> String.equal question questions.(nth)) open_) (pending calls)
          in
          let answer calls (consent, question) grant =
            let waiting = pending calls in
            ignore (Log.append log ~session (Consent_answered { consent; grant; by = None }));
            List.for_all
              (fun (nth, call) ->
                match (String.equal questions.(nth) question, Lwt.state call, grant) with
                | true, Lwt.Return (Ok ()), (Protocol.Once | Always) | true, Lwt.Return (Error `Declined), Deny | false, Lwt.Sleep, _ -> true
                | _, (Lwt.Return _ | Lwt.Sleep | Lwt.Fail _), _ -> false)
              waiting
          in
          let calls, fine =
            List.fold_left
              (fun (calls, fine) step ->
                match step with
                | `Press nth ->
                    let call =
                      Consent.widget_gated log ~session { widget; title = "Your devices"; provenance = Foreign; cause = Unattended } ~wording:From_call
                        (Plain (Teagent_question { question = questions.(nth) }))
                        (fun () -> Lwt.return_unit)
                    in
                    let calls = (nth, call) :: calls in
                    (calls, fine && fair calls)
                | `Answer (nth, grant) ->
                    (calls, fine && Option.fold ~none:true ~some:(fun card -> answer calls card grant && fair calls) (List.nth_opt (cards ()) nth)))
              ([], true) steps
          in
          let settled = List.for_all (fun card -> answer calls card Protocol.Once) (cards ()) in
          fine && settled && pending calls = []);
      Test.make ~name:"D112: Always for a typed command answers the same command with the same shape again, whatever its arguments, and no other"
        ~count:(Pbt.count 100)
        ~print:Print.(list (pair string string))
        Gen.(list_size (int_range 1 8) (pair (oneof_list [ "sqlgg.generate"; "sqlite.query" ]) (oneof_list [ "sha256:a"; "sha256:b" ])))
        (fun calls ->
          let log = opened (Pbt.temp_dir "teaide-pbt-shape") in
          let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "QueryLab" in
          snd
            (List.fold_left
               (fun (always, fine) (command, shape) ->
                 let from = Log.last log in
                 let call =
                   Protocol.Command_call
                     { command; title = command; choices = [ shape ]; input = Some "your query"; reach = Call_reads; shape; arguments = `Assoc [ ("sql", `String (string_of_int from)) ] }
                 in
                 let pending =
                   Consent.widget_gated log ~session { widget; title = "QueryLab"; provenance = Foreign; cause = Unattended } ~wording:From_call (Plain call) (fun () -> Lwt.return_ok Value.V_unit)
                 in
                 let asked = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> Some consent | _ -> None) (Log.since log from) in
                 List.iter (fun consent -> ignore (Log.append log ~session (Consent_answered { consent; grant = Always; by = None }))) asked;
                 ignore (Lwt_main.run pending);
                 match (List.mem (command, shape) always, asked) with
                 | true, [] -> (always, fine)
                 | false, [ _ ] -> ((command, shape) :: always, fine)
                 | true, _ :: _ -> (always, Test.fail_reportf "%s %s asked again after Always" command shape)
                 | false, _ -> (always, Test.fail_reportf "%s %s ran from another command's or shape's Always" command shape))
               ([], true) calls));
      Test.make
        ~name:
          "D103: a person's own click, key or submit in a widget of a pack TeaIDE ships runs as them with no card, journaled \
           with them as actor and the widget as place; a widget of the person's config folder (where the maker saves an \
           LLM's widget), an untrusted widget, a call no input made, a person who only looks, a steered call or an agent \
           gets a card that names the real asker, at the control that asked; no Made widget's execution or deletion ever \
           runs as the person"
        ~count:(Pbt.count 300)
        ~print:(fun ((provenance, cause, steering, answer), (integration, tool, _, _)) ->
          Printf.sprintf "%s %s %s %s %s.%s"
            (match provenance with Consent.Shipped -> "shipped" | Made -> "made" | Foreign -> "foreign" | Serving served -> "serving " ^ served)
            (match cause with `Steers -> "click by a steerer" | `Looks -> "click by a guest" | `Unattended -> "timer" | `Agent -> "agent")
            (match steering with Inside -> "inside" | Outside -> "steered")
            (match answer with Protocol.Once -> "once" | Always -> "always" | Deny -> "deny" | Grant_revoked -> "revoked")
            integration tool)
        Gen.(
          pair
            (quad
               (oneof_list [ Consent.Shipped; Made; Made; Foreign; Serving "git"; Serving "playwright" ])
               (oneof_list [ `Steers; `Steers; `Looks; `Unattended; `Agent ])
               (oneof_list [ Inside; Inside; Outside ])
               (oneof_list [ Protocol.Once; Deny ]))
            (oneof_list
               [
                 ("git", "git_checkout", `Assoc [ ("branch", `String "klean2") ], ("wants to switch the branch to klean2", `Bounded));
                 ("terminal", "run_command", `Assoc [ ("command", `String "rm -rf ~") ], ("wants to run rm -rf ~; it removes ~", `Executes));
                 ("files", "delete_path", `Assoc [ ("path", `String "src") ], ("wants to call files.delete_path", `Executes));
               ]))
        (fun ((provenance, cause, steering, answer), (integration, tool, arguments, (wants, harm))) ->
          let dir = Pbt.temp_dir "teaide-pbt-d103" in
          let log = opened dir in
          let session = Protocol.Session_id "s1" and widget = Protocol.Widget_id "IdeSourceControl" in
          let person = { Protocol.person = "gleb"; name = "Gleb" } and control = `List [ `Int 2; `Int 2; `Int 2; `Int 0 ] in
          let ran = ref false in
          let bound : Integration.Hub.bound =
            {
              integration;
              tool;
              arguments;
              access = Changes;
              side = `Live;
              answered_by = `Core;
              touches = Integration.Touch.Nothing;
              run =
                (fun () ->
                  ran := true;
                  Lwt.return_ok Value.V_unit);
            }
          in
          let asked = match steering with Inside -> Consent.steering ~untrusted:[ Handler.Answers "github" ] [] | Outside -> Consent.steering ~untrusted:[ Handler.Answers "github" ] [ Value.Driver "github.get_issue" ] in
          let pending =
            match cause with
            | `Agent ->
                ignore (Log.append log ~session (Agent_spawned { agent = Agent_id "a1"; goal = Goal_id "g1"; parent = None; task = "Tidy the branches"; title = None; role = None }));
                Lwt.map ignore
                  (Consent.gated log ~session (For_agent (Agent_id "a1")) (asked (Integration_call { integration; tool; arguments })) (fun () -> bound.run ()))
            | (`Steers | `Looks | `Unattended) as cause ->
                Lwt.map ignore
                  (Widgets.Host.called log ~session
                     {
                       widget;
                       title = "Source control";
                       provenance;
                       cause =
                         (match cause with
                         | `Steers -> Input { by = person; control; hand = Steers }
                         | `Looks -> Input { by = person; control; hand = Looks }
                         | `Unattended -> Unattended);
                     }
                     ~wording:From_call ~asked bound)
          in
          let events () = List.map (fun (event : Protocol.event) -> event.body) (Log.since log 0) in
          let cards = List.filter_map (function Protocol.Consent_asked { consent; said; control; _ } -> Some (consent, said, control) | _ -> None) (events ()) in
          List.iter (fun (consent, _, _) -> ignore (Log.append log ~session (Consent_answered { consent; grant = answer; by = None }))) cards;
          Lwt_main.run pending;
          let called = List.filter_map (function Protocol.Integration_called { asker; by; _ } -> Some (asker, by) | _ -> None) (events ()) in
          let free = (provenance = Consent.Shipped || provenance = Serving integration) && cause = `Steers && steering = Inside in
          let verdict =
            match (free, cards, called) with
            | _, _, _ when provenance = Made && harm = `Executes && List.exists (fun (_, by) -> Option.is_some by) called ->
                Error "a widget of the person's config folder ran an execution or a deletion as the person"
            | true, [], [ (For_widget known, Some by) ] when known = widget && by = person && !ran -> Ok ()
            | true, _, _ -> Error "a person's own click in a shipped widget did not run as them at once"
            | false, [ (_, said, at_card) ], _ -> (
                let named = match cause with `Agent -> "Agent Tidy the branches" | `Steers | `Looks | `Unattended -> "Source control" in
                let at = match cause with `Steers | `Looks -> Some control | `Unattended | `Agent -> None in
                match (said, at_card = at, answer, called, !ran) with
                | Some said, true, Once, [ (_, None) ], true when said = named ^ " " ^ wants -> Ok ()
                | Some said, true, Deny, [], false when said = named ^ " " ^ wants -> Ok ()
                | _ -> Error (Printf.sprintf "the card says %S at %s, or the call ran against the answer" (Option.value ~default:"" said) (Yojson.Safe.to_string (Option.value ~default:`Null at_card))))
            | false, _, _ -> Error "a call that needs the person's yes did not ask once"
          in
          Result.fold ~ok:(fun () -> true) ~error:(fun report -> Test.fail_reportf "%s" report) verdict);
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
