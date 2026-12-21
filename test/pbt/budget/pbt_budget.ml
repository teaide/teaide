open QCheck2

let shown = function Budget.Reads key -> "read " ^ key | Search key -> "search " ^ key | Changes -> "change"

let () =
  Pbt.run
    [
      Test.make
        ~name:"no sequence of calls runs more than the cap or three searches, and no call runs twice with no change between"
        ~count:(Pbt.count 500)
        ~print:(fun calls -> String.concat ", " (List.map shown calls))
        Gen.(
          list_size (int_range 0 160)
            (oneof_weighted
               [
                 (3, map (fun key -> Budget.Reads (string_of_int key)) (int_range 0 60));
                 (2, map (fun key -> Budget.Search (string_of_int key)) (int_range 0 6));
                 (1, return Budget.Changes);
                 (4, map (fun key -> Budget.Reads (string_of_int key)) (int_range 0 1_000_000));
               ]))
        (fun calls ->
          let step (budget, ran, searched, since) call =
            let budget, verdict = Budget.asked budget call in
            match (verdict, call) with
            | Budget.Run, Budget.Changes -> Ok (budget, ran + 1, searched, [])
            | Run, (Reads _ | Search _) when List.mem call since -> Error ("ran twice with no change between: " ^ shown call)
            | Run, Search _ -> Ok (Budget.answered budget call (), ran + 1, searched + 1, call :: since)
            | Run, Reads _ -> Ok (Budget.answered budget call (), ran + 1, searched, call :: since)
            | (Repeated _ | Searches_spent | Spent), _ -> Ok (budget, ran, searched, since)
          in
          match List.fold_left (fun state call -> Result.bind state (fun state -> step state call)) (Ok (Budget.start Program, 0, 0, [])) calls with
          | Error report -> Test.fail_report report
          | Ok (_, ran, searched, _) ->
              (ran <= Budget.cap || Test.fail_reportf "%d calls ran" ran) && (searched <= Budget.searches || Test.fail_reportf "%d searches ran" searched));
      Test.make ~name:"a turn of different calls runs exactly the cap, then every call is spent and the turn has ended" ~count:(Pbt.count 50)
        Gen.(int_range 1 40)
        (fun extra ->
          let budget, verdicts =
            List.fold_left
              (fun (budget, verdicts) key ->
                let budget, verdict = Budget.asked budget (Budget.Reads (string_of_int key)) in
                (budget, verdict :: verdicts))
              (Budget.start Program, [])
              (List.init (Budget.cap + extra) Fun.id)
          in
          let ran, spent = List.partition (function Budget.Run -> true | Repeated _ | Searches_spent | Spent -> false) verdicts in
          List.length ran = Budget.cap
          && List.for_all (function Budget.Spent -> true | Run | Repeated _ | Searches_spent -> false) spent
          && match Budget.standing budget with Ended -> true | Going -> false);
      Test.make ~name:"a session's turn runs every call, repeated or not, and counts each one" ~count:(Pbt.count 200)
        ~print:(fun calls -> String.concat ", " (List.map shown calls))
        Gen.(
          list_size (int_range 0 400)
            (oneof_weighted
               [ (3, map (fun key -> Budget.Reads (string_of_int key)) (int_range 0 3)); (1, map (fun key -> Budget.Search (string_of_int key)) (int_range 0 2)); (1, return Budget.Changes) ]))
        (fun calls ->
          let budget, ran =
            List.fold_left
              (fun (budget, ran) call ->
                match Budget.asked budget call with
                | budget, Budget.Run -> (Budget.answered budget call (), ran + 1)
                | budget, (Repeated _ | Searches_spent | Spent) -> (budget, ran))
              (Budget.start Session, 0) calls
          in
          ran = List.length calls && Budget.made budget = ran && match Budget.standing budget with Going -> true | Ended -> false);
    ]
