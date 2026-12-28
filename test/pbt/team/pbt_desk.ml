(* People rule on one change under the review policy while carrying a decision out may fail: a decision is carried out
   exactly when the policy has one, a person may press again until it is done, and nothing happens once it is. *)
open QCheck2

type carrying = Works | Fails [@@deriving show { with_path = false }]
type press = { who : int; verdict : [ `Approve | `Changes ]; carrying : carrying } [@@deriving show { with_path = false }]

let people = [| "ravi-patel"; "maya-chen"; "sam-okafor" |]

let holds (approvals, asker, presses) =
  let session = Protocol.Session_id "s" and diff = Protocol.Diff_id "d" in
  let log = Result.get_ok (Log.open_ ~dir:(Pbt.temp_dir "teaide-pbt-desk")) in
  let append body = ignore (Log.append log ~session body) in
  append (Diff_staged { diff; author = By_person; claim = "c"; hunks = []; unshown = None });
  let handle who = Result.get_ok (Team.Handle.of_string people.(who)) in
  let permit who =
    Result.get_ok
      (Team.Permit.grant (Team.Member.seated { handle = handle who; name = people.(who); email = ""; team = ""; title = ""; layer = None; github = None } Approver) Rule)
  in
  let now = ref Works and done_ = ref [] in
  let carry named closes = match !now with
    | Fails -> Lwt.return_error (Protocol.Diff_not_found { diff })
    | Works -> done_ := named :: !done_; append closes; Lwt.return_ok ()
  in
  let desk =
    Team.Desk.create log ~session { accept = (fun _ -> carry `Accepted (Diff_accepted { diff })); ask_changes = (fun _ ~note -> carry `Returned (Diff_returned { diff; note })) }
  in
  let need = Team.Policy.need (Team.Policy.make [ Approvals approvals; Independent ]) ~owners_of:(fun _ -> []) { paths = []; asker = Option.map handle asker } in
  let press (said, closed) { who; verdict; carrying } =
    now := carrying;
    let given = match verdict with `Approve -> Team.Review.Approve | `Changes -> Ask_changes "why" in
    let answer = Lwt_main.run (Team.Desk.rule desk (permit who) ~need ~stands_for:(fun _ _ -> []) (Diff diff) given) in
    match closed with
    | Some _ -> (
        match answer with Error (Diff_settled _) -> (said, closed) | Ok _ | Error _ -> Test.fail_report "a settled change was ruled on")
    | None -> (
        let repeated = List.assoc_opt who said = Some verdict in
        let said = (who, verdict) :: List.remove_assoc who said in
        let counted = List.filter (fun (who, _) -> Some who <> asker) said in
        let decided =
          match (List.exists (fun (_, verdict) -> verdict = `Changes) counted, verdict) with
          | true, `Changes -> Some `Returned
          | true, `Approve -> None
          | false, _ -> if List.length counted >= approvals then Some `Accepted else None
        in
        match (decided, carrying, answer) with
        | Some outcome, Works, Ok _ when List.hd !done_ = outcome -> (said, Some outcome)
        | Some _, Fails, Error (Diff_not_found _) -> (said, None)
        | None, _, Error (Already_ruled _) when repeated -> (said, None)
        | None, _, Ok _ when not repeated -> (said, None)
        | _ -> Test.fail_reportf "%s said %s%s and got %s" people.(who) (match verdict with `Approve -> "yes" | `Changes -> "no") (if repeated then " again" else "") (match answer with Ok _ -> "a yes" | Error problem -> Protocol.problem_name problem))
  in
  let _, closed = List.fold_left press ([], None) presses in
  !done_ = Option.to_list closed || Test.fail_reportf "carried out %d times" (List.length !done_)

let () =
  let who = Gen.int_range 0 (Array.length people - 1) in
  Pbt.run
    [
      Test.make ~name:"a decision is carried out once the policy has it, can be pressed again when that failed, and never twice" ~count:(Pbt.count 300)
        ~print:Print.(triple int (option int) (list show_press))
        Gen.(
          triple (int_range 1 3) (option who)
            (list_size (int_range 1 9)
               (map3 (fun who verdict carrying -> { who; verdict; carrying }) who
                  (oneof_weighted [ (3, pure `Approve); (1, pure `Changes) ])
                  (oneof_list [ Works; Fails ]))))
        holds;
    ]
