open QCheck2
open Cloud_wire

(** One thing a person, a provider, a core or an attacker does to the sign-ins under way. *)
type step =
  | Start
  | Show of int
  | Send of int
  | Return of int * returning
  | Settle of int * settling
  | Poll of int
  | Poll_forged
  | Cancel of int
  | Wait of float

(** Which state comes back from the provider. *)
and returning = Its_state | Used_state | Made_up

and settling = Verified | Refused

(** What the model knows of one sign-in. *)
type known = { page : Cloud_server.Sign_ins.Page.t; poll : Pending.Poll.t; until : float; mutable stage : stage; mutable states : string list }

and stage = Shown | Sent of string | Checking | Signed | Failed | Gone

let answer =
  {
    Sign_in.account = { Account.id = Account.Id.fresh Cloud_seal.Entropy.octets; name = Option.get (Name.of_string "Gleb") };
    session = Session.fresh_account Cloud_seal.Entropy.octets;
    via = Via.With Github;
  }

let machine =
  Test.make ~name:"a sign-in answers its core once, signed only after its page sent it on and its state came back once, and never after 15 minutes"
    ~count:(Pbt.count 300)
    ~print:(fun steps ->
      String.concat "; "
        (List.map
           (function
             | Start -> "start"
             | Show n -> Printf.sprintf "show #%d" n
             | Send n -> Printf.sprintf "send #%d" n
             | Return (n, its) -> Printf.sprintf "return #%d %s" n (match its with Its_state -> "its state" | Used_state -> "a used state" | Made_up -> "a made-up state")
             | Settle (n, how) -> Printf.sprintf "settle #%d %s" n (match how with Verified -> "verified" | Refused -> "refused")
             | Poll n -> Printf.sprintf "poll #%d" n
             | Poll_forged -> "poll with a forged secret"
             | Cancel n -> Printf.sprintf "cancel #%d" n
             | Wait seconds -> Printf.sprintf "wait %.0fs" seconds)
           steps))
    Gen.(
      list_size (int_range 1 40)
        (oneof_weighted
           [
             (3, return Start);
             (3, map (fun n -> Show n) (int_range 0 4));
             (4, map (fun n -> Send n) (int_range 0 4));
             (4, map2 (fun n its -> Return (n, its)) (int_range 0 4) (oneof_list [ Its_state; Its_state; Used_state; Made_up ]));
             (3, map2 (fun n how -> Settle (n, how)) (int_range 0 4) (oneof_list [ Verified; Refused ]));
             (4, map (fun n -> Poll n) (int_range 0 4));
             (1, return Poll_forged);
             (1, map (fun n -> Cancel n) (int_range 0 4));
             (2, map (fun seconds -> Wait seconds) (oneof_list [ 1.; 60.; 899.; 901. ]));
           ]))
    (fun steps ->
      let t = ref (Cloud_server.Sign_ins.empty ~most:64) and now = ref 1000. and known = ref [||] and failed = ref [] in
      let expect what holds = match holds with true -> () | false -> failed := what :: !failed in
      let nth n = match n < Array.length !known with true -> Some !known.(n) | false -> None in
      let live sign_in = sign_in.until > !now in
      let is problem = function Error (`Problem found) -> found = problem | Ok _ -> false in
      List.iter
        (fun step ->
          match step with
          | Start -> (
              match Cloud_server.Sign_ins.start !t ~now:!now ~random:Cloud_seal.Entropy.octets (With Github) with
              | Error _ -> expect "a start with room is never refused" false
              | Ok (next, pending, poll) ->
                  expect "a sign-in starts shown, for 15 minutes" (pending.step = Shown && pending.until = !now +. 900.);
                  expect "its code reads back" (Option.fold ~none:false ~some:(User_code.equal pending.code) (User_code.of_string (User_code.to_string pending.code)));
                  t := next;
                  Array.iter (fun sign_in -> match live sign_in with true -> () | false -> sign_in.stage <- Gone) !known;
                  known := Array.append !known [| { page = pending.page; poll; until = pending.until; stage = Shown; states = [] } |])
          | Show n ->
              Option.iter
                (fun sign_in ->
                  match (Cloud_server.Sign_ins.shown !t ~now:!now sign_in.page, sign_in.stage) with
                  | Ok pending, (Shown | Sent _ | Checking | Signed | Failed) -> expect "a live page shows its sign-in" (live sign_in && Cloud_server.Sign_ins.Page.equal pending.page sign_in.page)
                  | Ok _, Gone -> expect "a collected, expired or cancelled page is gone" false
                  | Error _, Gone -> ()
                  | Error _ as refusal, _ -> expect "only an expired page refuses to show" ((not (live sign_in)) && is Problem.Sign_in_expired refusal))
                (nth n)
          | Send n ->
              Option.iter
                (fun sign_in ->
                  match (Cloud_server.Sign_ins.send !t ~now:!now ~random:Cloud_seal.Entropy.octets sign_in.page, sign_in.stage) with
                  | Ok (next, _, sent), (Shown | Sent _ | Checking) ->
                      expect "a live sign-in sends" (live sign_in);
                      expect "each send has a state of its own" (not (List.mem sent.state sign_in.states));
                      t := next;
                      sign_in.stage <- Sent sent.state;
                      sign_in.states <- sent.state :: sign_in.states
                  | Ok _, (Signed | Failed | Gone) -> expect "a settled or gone sign-in never sends again" false
                  | Error _, (Signed | Failed | Gone) -> ()
                  | Error _, (Shown | Sent _ | Checking) -> expect "a live sign-in under way always sends" (not (live sign_in)))
                (nth n)
          | Return (n, its) ->
              Option.iter
                (fun sign_in ->
                  let state =
                    match (its, sign_in.stage, sign_in.states) with
                    | Its_state, Sent state, _ -> state
                    | (Its_state | Used_state), _, state :: _ -> state
                    | _ -> "a made-up state"
                  in
                  let current = match sign_in.stage with Sent current -> String.equal current state | Shown | Checking | Signed | Failed | Gone -> false in
                  match (Cloud_server.Sign_ins.returned !t ~now:!now ~state, current) with
                  | Ok (next, pending, sent), true ->
                      expect "the state finds its own sign-in" (Cloud_server.Sign_ins.Page.equal pending.page sign_in.page && String.equal sent.state state && live sign_in);
                      t := next;
                      sign_in.stage <- Checking
                  | Ok _, false -> expect "a used or made-up state finds nothing" false
                  | refusal, true -> expect "the current state of an expired sign-in is refused as expired" ((not (live sign_in)) && is Problem.Sign_in_expired refusal)
                  | refusal, false -> expect "a used or made-up state is unknown" (is Problem.Sign_in_unknown refusal))
                (nth n)
          | Settle (n, how) ->
              Option.iter
                (fun sign_in ->
                  match (sign_in.stage, how) with
                  | Checking, Verified ->
                      t := Cloud_server.Sign_ins.settle !t sign_in.page (Signed answer);
                      sign_in.stage <- Signed
                  | Checking, Refused ->
                      t := Cloud_server.Sign_ins.settle !t sign_in.page (Failed "refused");
                      sign_in.stage <- Failed
                  | (Shown | Sent _ | Signed | Failed | Gone), _ -> ())
                (nth n)
          | Poll n ->
              Option.iter
                (fun sign_in ->
                  let next, polled = Cloud_server.Sign_ins.poll !t ~now:!now sign_in.poll in
                  t := next;
                  match (sign_in.stage, live sign_in, polled) with
                  | Gone, _, refusal -> expect "a collected, expired or cancelled sign-in is unknown" (is Problem.Sign_in_unknown refusal)
                  | _, false, refusal ->
                      expect "an expired sign-in answers expired, once" (is Problem.Sign_in_expired refusal);
                      sign_in.stage <- Gone
                  | Signed, true, Ok (Signed signed) ->
                      expect "the core gets the account" (Account.Id.equal signed.account.id answer.account.id);
                      sign_in.stage <- Gone
                  | Failed, true, refusal ->
                      expect "a refused sign-in answers failed, once" (is (Problem.Sign_in_failed "refused") refusal);
                      sign_in.stage <- Gone
                  | (Shown | Sent _ | Checking), true, Ok Waiting -> ()
                  | _, true, _ -> expect "a live sign-in under way waits; a settled one answers" false)
                (nth n)
          | Poll_forged -> expect "a forged poll secret is unknown" (is Problem.Sign_in_unknown (snd (Cloud_server.Sign_ins.poll !t ~now:!now (Pending.Poll.fresh Cloud_seal.Entropy.octets))))
          | Cancel n ->
              Option.iter
                (fun sign_in ->
                  t := Cloud_server.Sign_ins.cancel !t sign_in.poll;
                  sign_in.stage <- Gone)
                (nth n)
          | Wait seconds -> now := !now +. seconds)
        steps;
      match !failed with [] -> true | failed -> Test.fail_reportf "%s" (String.concat "; " (List.rev failed)))

let () = Pbt.run [ machine ]
