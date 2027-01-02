(* Who waits for the person to open a folder: the pure steps against a model, and find_project over them. *)
open QCheck2
open Lwt.Syntax

type move = Want of int | Allow of int | Decline of int | Leave of int [@@deriving show { with_path = false }]

(** What the person has said to a chat so far. *)
type said = Nothing_yet | Refused

(** One chat that looks for a project. *)
type chat = {
  asker : Protocol.capability_asker;
  left : unit Lwt.t;
  leave : unit Lwt.u;
  mutable cards : Protocol.grant Lwt.u list;  (** The open questions it shows. *)
  mutable said : said;
  mutable calls : (Yojson.Safe.t, Integration.Hub.error) result Lwt.t list;
}

let moves =
  Gen.(
    list_size (int_range 1 14)
      (let* chat = int_range 0 2 in
       oneof_weighted [ (5, pure (Want chat)); (1, pure (Allow chat)); (2, pure (Decline chat)); (2, pure (Leave chat)) ]))

let print = Print.list show_move

let steps =
  Test.make ~name:"every asker that waits was told to ask, and is let in by a yes or turned away by its own no or its end" ~count:(Pbt.count 2000) ~print moves (fun moves ->
      let step (approvals, waiting) move =
        let asked, event =
          match move with
          | Want asker -> (asker, Node.Approvals.Wants asker)
          | Allow asker -> (asker, Allowed)
          | Decline asker -> (asker, Declined asker)
          | Leave asker -> (asker, Left asker)
        in
        let approvals, verdict = Node.Approvals.step approvals event in
        let waits = List.mem asked waiting in
        match (move, verdict) with
        | Want _, Ask when not waits -> (approvals, asked :: waiting)
        | Want _, Join when waits -> (approvals, waiting)
        | Allow _, Let_in askers when List.sort compare askers = List.sort compare waiting -> (approvals, [])
        | (Decline _ | Leave _), Turn_away asker when waits && asker = asked -> (approvals, List.filter (( <> ) asked) waiting)
        | (Decline _ | Leave _), Nothing when not waits -> (approvals, waiting)
        | _ -> Test.fail_reportf "%s was answered wrong" (show_move move)
      in
      ignore (List.fold_left step (Node.Approvals.fresh, []) moves);
      true)

let settle () = Lwt_list.iter_s Lwt.pause (List.init 30 ignore)

let searched =
  Test.make ~name:"a chat that looks for a project always shows its own question or has its answer, whatever other chats did" ~count:(Pbt.count 60) ~print moves (fun moves ->
      let home = Unix.realpath (Pbt.temp_dir "teaide-pbt-approvals") in
      let wanted = Filename.basename home ^ "-wanted" in
      List.iter (fun folder -> Unix.mkdir (Filename.concat home folder) 0o755) [ "launcher"; "code"; "code/" ^ wanted; "code/" ^ wanted ^ "/.git" ];
      Unix.putenv "HOME" home;
      Unix.putenv "TEAIDE_HOME" (Filename.concat home "state");
      let hub = Integration.Hub.start ~project:(Filename.concat home "launcher") ~path:[] in
      Result.iter_error (fun _ -> failwith "node") (Node.Served.host hub ~project:(Filename.concat home "launcher") ~room:(Node.Served.Launcher { started_in = home }));
      let chats =
        List.init 3 (fun number ->
            let left, leave = Lwt.wait () in
            { asker = Asked_by_question { question = Question_id ("k" ^ string_of_int number) }; left; leave; cards = []; said = Nothing_yet; calls = [] })
      in
      let opened = ref `Closed in
      let pending promise = match Lwt.state promise with Lwt.Sleep -> true | Return _ | Fail _ -> false in
      let want chat =
        let ask ~granted _ =
          let answer, said = Lwt.task () in
          chat.cards <- said :: chat.cards;
          let closed () = chat.cards <- List.filter (( != ) said) chat.cards in
          Lwt.finalize (fun () -> Lwt.pick [ answer; Lwt.map (fun () -> Protocol.Once) (Lwt.protected granted) ]) (fun () -> closed (); Lwt.return_unit)
        in
        let call () = Integration.Hub.call hub ~integration:Node.Served.integration ~tool:"find_project" (`Assoc [ ("name", `String wanted) ]) in
        chat.calls <- Node.Served.with_project_permission { asker = chat.asker; left = (fun () -> chat.left); ask } call :: chat.calls
      in
      let reply chat grant =
        match chat.cards with
        | [] -> ()
        | said :: _ ->
            (match grant with Protocol.Once | Always -> opened := `Open | Deny | Grant_revoked -> chat.said <- Refused);
            Lwt.wakeup_later said grant
      in
      let found call =
        match Lwt.state call with
        | Lwt.Return (Ok json) -> ( match Yojson.Safe.Util.(to_list (member "projects" json)) with [] -> `Not_found | _ :: _ -> `Found)
        | Return (Error _) | Fail _ -> `Not_found
        | Sleep -> `Waits
      in
      let holds move =
        List.iteri
          (fun number chat ->
            let waits = List.exists pending chat.calls in
            let fail words = Test.fail_reportf "after %s, chat %d %s" (show_move move) number words in
            (match (!opened, chat.said, pending chat.left) with
            | `Closed, Nothing_yet, true when List.exists (fun call -> found call <> `Waits) chat.calls -> fail "was answered though nobody said anything to it"
            | `Open, Nothing_yet, true when List.exists (fun call -> found call <> `Found) chat.calls -> fail "did not find the project in the folder that was opened"
            | (`Closed | `Open), (Nothing_yet | Refused), _ -> ());
            match (waits, chat.cards, pending chat.left) with
            | true, [], _ -> fail "waits and shows no question"
            | _, _ :: _, false -> fail "ended and still shows a question"
            | _, _ :: _ :: _, _ -> fail "shows two questions"
            | false, _ :: _, _ -> fail "shows a question nobody waits for"
            | true, [ _ ], true | false, [], _ -> ())
          chats
      in
      let moved move =
        (match move with
        | Want number -> ( match List.nth chats number with { left; _ } as chat when pending left -> want chat | _ -> ())
        | Allow number -> reply (List.nth chats number) Protocol.Once
        | Decline number -> reply (List.nth chats number) Protocol.Deny
        | Leave number -> ( match List.nth chats number with { left; leave; _ } when pending left -> Lwt.wakeup_later leave () | _ -> ()));
        let rec quiet tries =
          let* () = settle () in
          match holds move with
          | () -> Lwt.return_unit
          | exception problem -> ( match tries with 0 -> Lwt.fail problem | _ -> Lwt.bind (Duration.sleep (Duration.of_ms 10)) (fun () -> quiet (tries - 1)))
        in
        quiet 100
      in
      Lwt_main.run (Lwt_list.iter_s moved moves);
      true)

let () = Pbt.run [ steps; searched ]
