(* The cards a person answers, over any order of asks, answers and stops: an ask is settled once, by the first answer to
   its card; a card is settled once; and no card stays open that nobody waits for. *)
open QCheck2

type asker = First_agent | Second_agent | Widget | Teaide [@@deriving show { with_path = false }]
type way = Asks | Asks_for_grant [@@deriving show { with_path = false }]
type said = Once | Always | Deny [@@deriving show { with_path = false }]

(** What happens next; a number picks among the asks so far. *)
type step =
  | Ask of { asker : asker; command : int; way : way }
  | Answer of int * said
  | Revoke of int
  | Stop of int
  | Time_passes
[@@deriving show { with_path = false }]

(** What an ask came to, as its caller sees it. *)
type outcome = Granted of Protocol.grant | Consented of Device.consent | Stopped

type ask = { consent : Protocol.consent_id option; promise : outcome Lwt.t; stopped : [ `No | `While_waiting ] ref }

let () =
  let step =
    Gen.(
      oneof_weighted
        [
          (4, map3 (fun asker command way -> Ask { asker; command; way }) (oneof_list [ First_agent; Second_agent; Widget; Teaide ]) (int_range 0 1) (oneof_weighted [ (4, pure Asks); (1, pure Asks_for_grant) ]));
          (3, map2 (fun at said -> Answer (at, said)) nat_small (oneof_list [ Once; Always; Deny ]));
          (1, map (fun at -> Revoke at) nat_small);
          (3, map (fun at -> Stop at) nat_small);
          (2, pure Time_passes);
        ])
  in
  let held = ref None in
  let session = Protocol.Session_id "s1" in
  Pbt.run
    [
      Test.make ~name:"every ask is settled once by its card, a card is settled once, and none stays open for nobody" ~count:(Pbt.count 400)
        ~print:Print.(list show_step)
        Gen.(list_size (int_range 1 25) step)
        (fun steps ->
          Option.iter Log.close !held;
          let log = Result.get_ok (Log.open_ ~dir:(Pbt.temp_dir "teaide-pbt-consent")) in
          held := Some log;
          let answers consent = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_answered answered when answered.consent = consent -> Some answered.grant | _ -> None) (Log.since log 0) in
          let cards () = List.filter_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> Some consent | _ -> None) (Log.since log 0) in
          let passes () = Lwt_main.run (Lwt.bind (Lwt.pause ()) Lwt.pause) in
          let picked asks at = match asks with [] -> None | _ :: _ -> Some (List.nth asks (at mod List.length asks)) in
          let asks =
            List.fold_left
              (fun asks step ->
                match step with
                | Ask { asker; command; way } ->
                    let call = Protocol.Integration_call { integration = "terminal"; tool = "run_command"; arguments = `Assoc [ ("command", `String (Printf.sprintf "rm -rf build%d" command)) ] } in
                    let asker : Protocol.asker =
                      match asker with First_agent -> For_agent (Agent_id "a1") | Second_agent -> For_agent (Agent_id "a2") | Widget -> For_widget (Widget_id "Shop") | Teaide -> For_teaide
                    in
                    let open_before = List.filter (fun consent -> answers consent = []) (cards ()) in
                    let from = Log.last log in
                    let promise =
                      match way with
                      | Asks -> Lwt.map (fun consent -> Consented consent) (Consent.ask log ~session asker (Plain call))
                      | Asks_for_grant -> Lwt.map (fun grant -> Granted grant) (Consent.granted log ~session asker ~said:"May it?" call)
                    in
                    let fresh = List.find_map (fun (event : Protocol.event) -> match event.body with Consent_asked { consent; _ } -> Some consent | _ -> None) (Log.since log from) in
                    let shared () =
                      List.find_opt
                        (fun consent ->
                          List.exists
                            (fun (event : Protocol.event) -> match event.body with Consent_asked asked -> asked.consent = consent && asked.asker = asker && asked.call = call | _ -> false)
                            (Log.since log 0))
                        open_before
                    in
                    let consent = match (Lwt.state promise, fresh) with Return _, None -> None | _, Some consent -> Some consent | (Sleep | Fail _), None -> shared () in
                    asks @ [ { consent; promise = Lwt.catch (fun () -> promise) (function Lwt.Canceled -> Lwt.return Stopped | problem -> Lwt.fail problem); stopped = ref `No } ]
                | Answer (at, said) ->
                    Option.iter
                      (fun consent ->
                        if answers consent = [] then
                          ignore (Log.append log ~session (Consent_answered { consent; grant = (match said with Once -> Once | Always -> Always | Deny -> Deny); by = None })))
                      (Option.bind (picked asks at) (fun ask -> ask.consent));
                    asks
                | Revoke at ->
                    Option.iter
                      (fun consent -> if answers consent = [ Protocol.Always ] then ignore (Log.append log ~session (Consent_answered { consent; grant = Grant_revoked; by = None })))
                      (Option.bind (picked asks at) (fun ask -> ask.consent));
                    asks
                | Stop at ->
                    Option.iter
                      (fun ask ->
                        (match (Lwt.state ask.promise, ask.consent) with
                        | Sleep, Some consent when answers consent = [] -> ask.stopped := `While_waiting
                        | _ -> ());
                        Lwt.cancel ask.promise)
                      (picked asks at);
                    asks
                | Time_passes ->
                    passes ();
                    asks)
              [] steps
          in
          passes ();
          passes ();
          List.iter
            (fun { consent; promise; stopped } ->
              Option.iter
                (fun consent ->
                  match (Lwt.state promise, answers consent, !stopped) with
                  | Sleep, [], `No -> ()
                  | Sleep, _, _ -> Test.fail_report "an ask waits on a settled card, or after it was stopped"
                  | Return Stopped, _, `While_waiting -> ()
                  | Return Stopped, _ :: _, `No -> ()
                  | Return (Consented Agrees), (Once | Always) :: _, `No | Return (Consented Declines), (Deny | Grant_revoked) :: _, `No -> ()
                  | Return (Granted grant), first :: _, `No when grant = first -> ()
                  | _ -> Test.fail_report "an ask came to another end than its card")
                consent)
            asks;
          List.for_all
            (fun consent ->
              match answers consent with
              | [] ->
                  List.exists (fun ask -> ask.consent = Some consent && Lwt.is_sleeping ask.promise) asks
                  || Test.fail_report "a card stays open and nobody waits for it"
              | [ _ ] | [ Always; Grant_revoked ] -> true
              | _ -> Test.fail_report "a card was settled twice")
            (cards ()));
    ]
