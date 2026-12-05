open QCheck2

(** One goal and its change: who asked (if the journal says), the rulings on the change in order, and how it ended. *)
type story = {
  asker : string option;
  rulings : (string * [ `Approve | `Changes ]) list;
  ending : [ `Open | `Accepted | `Returned | `Merged of string ];
}

let story =
  let people = [ "sam"; "ravi"; "maya" ] in
  Gen.(
    map3
      (fun asker rulings ending -> { asker; rulings; ending })
      (option (oneof_list people))
      (list_size (int_range 0 6) (pair (oneof_list people) (oneof_list [ `Approve; `Changes ])))
      (oneof_list [ `Open; `Accepted; `Returned; `Merged "4f1c2a9e0b7d" ]))

let print story =
  Printf.sprintf "asked by %s; rulings [%s]; %s"
    (Option.value ~default:"nobody known" story.asker)
    (String.concat "; " (List.map (fun (by, verdict) -> by ^ (match verdict with `Approve -> " approves" | `Changes -> " asks for changes")) story.rulings))
    (match story.ending with `Open -> "open" | `Accepted -> "accepted" | `Returned -> "returned" | `Merged commit -> "merged as " ^ commit)

let card story =
  let goal = Protocol.Goal_id "g1" and diff = Protocol.Diff_id "d1" in
  let bodies =
    [ Protocol.Goal_created { goal; text = "Fix the crash" } ]
    @ Option.fold ~none:[] ~some:(fun by -> [ Protocol.Goal_asked { goal; by; name = String.capitalize_ascii by } ]) story.asker
    @ [
        Protocol.Goal_launched { goal; budget = 400000; branch = "teaide/g1"; model = "replay" };
        Protocol.Agent_spawned { agent = Agent_id "a1"; goal; parent = None; task = "Fix the crash"; title = Some "Fixer"; role = None };
        Protocol.Diff_staged { diff; author = By_agent (Agent_id "a1"); claim = "Guard the null"; hunks = [ { file = "src/app.ml"; before = "a"; after = "b" } ]; unshown = None };
      ]
    @ List.map
        (fun (by, verdict) ->
          Protocol.Review_ruled
            {
              item = Item_diff { diff };
              by;
              name = String.capitalize_ascii by;
              role = Role_approver;
              verdict = (match verdict with `Approve -> Verdict_approve | `Changes -> Verdict_changes { note = "Not yet" });
              stamp = "";
            })
        story.rulings
    @
    match story.ending with
    | `Open -> []
    | `Accepted -> [ Protocol.Diff_accepted { diff } ]
    | `Returned -> [ Protocol.Diff_returned { diff; note = "Not yet" } ]
    | `Merged commit -> [ Protocol.Diff_accepted { diff }; Protocol.Diff_merged { diff; goal; commit } ]
  in
  match Widgets.Evidence.of_events (List.mapi (fun at body -> { Protocol.seq = at + 1; ts = float_of_int at; session = Session_id "s"; body }) bodies) with
  | [ card ] -> card
  | cards -> Test.fail_reportf "%d cards for one change" (List.length cards)

let () =
  Pbt.run
    [
      Test.make ~name:"the card never calls the goal's asker \"not the author\", and says it of everyone else exactly when the asker is known"
        ~count:(Pbt.count 500) ~print story (fun story ->
          List.for_all
            (fun approval ->
              match (approval, story.asker) with
              | Widgets.Evidence.Not_the_author person, Some asker -> person.handle <> asker
              | Not_the_author _, None -> false
              | Approved_by person, Some asker -> person.handle = asker
              | Approved_by _, None -> true)
            (card story).approvals);
      Test.make ~name:"the approvers are exactly those whose latest ruling approves, once each" ~count:(Pbt.count 500) ~print story (fun story ->
          let latest = List.fold_left (fun seen (by, verdict) -> (by, verdict) :: List.remove_assoc by seen) [] story.rulings in
          let expected = List.sort String.compare (List.filter_map (fun (by, verdict) -> match verdict with `Approve -> Some by | `Changes -> None) latest) in
          List.sort String.compare (List.map (function Widgets.Evidence.Not_the_author person | Approved_by person -> person.handle) (card story).approvals) = expected);
      Test.make ~name:"a roll back is offered (the commit is told) exactly when the change was merged" ~count:(Pbt.count 300) ~print story (fun story ->
          let told = Yojson.Safe.Util.member "commit" (Widgets.Evidence.to_json (card story)) in
          match (story.ending, told) with
          | `Merged commit, `String said -> String.equal commit said
          | (`Open | `Accepted | `Returned), `Null -> true
          | _ -> false);
      Test.make ~name:"the card says who wrote the change and on which model, and asked by only when the journal says" ~count:(Pbt.count 200) ~print story (fun story ->
          let card = card story in
          card.writer.title = "Fixer" && card.writer.model = Some "replay" && Option.map (fun (person : Widgets.Evidence.person) -> person.handle) card.asker = story.asker);
    ]
