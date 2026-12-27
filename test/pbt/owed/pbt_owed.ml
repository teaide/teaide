(* An answer owed is given once, whichever comes first: the work's own, its breaking, or the turn's end; and a wire that
   closed meanwhile breaks nothing. *)
open QCheck2

(** What becomes of the work after so many steps of the loop. *)
type work = Gives of int | Breaks of int | Raises_at_once | Never [@@deriving show { with_path = false }]

type wire = Takes | Closed [@@deriving show { with_path = false }]

type case = { work : work; over : int option; wire : wire } [@@deriving show { with_path = false }]

let () =
  let rec after steps = if steps = 0 then Lwt.return_unit else Lwt.bind (Lwt.pause ()) (fun () -> after (steps - 1)) in
  let steps = Gen.int_range 0 5 in
  let case =
    Gen.map3
      (fun work over wire -> { work; over; wire })
      Gen.(oneof [ map (fun n -> Gives n) steps; map (fun n -> Breaks n) steps; pure Raises_at_once; pure Never ])
      (Gen.option steps) (Gen.oneof_list [ Takes; Closed ])
  in
  Pbt.run
    [
      Test.make ~name:"one answer, whatever comes first" ~count:(Pbt.count 500) ~print:show_case case (fun { work; over; wire } ->
          let sent = ref [] in
          let send answer =
            sent := answer :: !sent;
            match wire with Takes -> Lwt.return_unit | Closed -> Lwt.fail_with "closed"
          in
          let doing () =
            match work with
            | Gives n -> Lwt.map (fun () -> `Own) (after n)
            | Breaks n -> Lwt.bind (after n) (fun () -> Lwt.fail_with "broke")
            | Raises_at_once -> failwith "broke"
            | Never -> fst (Lwt.task ())
          in
          let over_after = Option.fold ~none:(fst (Lwt.wait ())) ~some:after over in
          Runtimes.Owed.answered ~over:over_after ~send ~otherwise:(function Turn_over -> `Over | Broke _ -> `Broke) doing;
          Lwt_main.run (after 20);
          let possible =
            match (work, over) with
            | Never, None -> []
            | Never, Some _ -> [ `Over ]
            | _, Some 0 -> [ `Over ]
            | Gives n, Some limit -> if n < limit then [ `Own ] else if n > limit then [ `Over ] else [ `Own; `Over ]
            | Breaks n, Some limit -> if n < limit then [ `Broke ] else if n > limit then [ `Over ] else [ `Broke; `Over ]
            | Gives _, None -> [ `Own ]
            | (Breaks _ | Raises_at_once), None | Raises_at_once, Some _ -> [ `Broke ]
          in
          match !sent with
          | [] -> possible = [] || Test.fail_report "no answer"
          | [ one ] -> List.mem one possible || Test.fail_report "another's answer"
          | _ -> Test.fail_report "more than one answer");
    ]
