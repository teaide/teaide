(* When a connection may close and when a silent core is given up, over any order of what happens. *)
open QCheck2

let () =
  let print_event = function Node.Owing.Asked -> "asked" | Answered -> "answered" | Hung_up -> "hung up" in
  let print_look = function Node.Hearing.Nothing_awaited -> "nothing awaited" | There -> "there" | Mute -> "mute" in
  Pbt.run
    [
      Test.make ~name:"a connection closes once, only when its asker hung up and every request it made is answered" ~count:(Pbt.count 1000)
        ~print:Print.(pair (list print_event) int)
        Gen.(pair (list_size (int_range 0 20) (oneof_weighted [ (4, pure Node.Owing.Asked); (3, pure Node.Owing.Answered); (1, pure Node.Owing.Hung_up) ])) (int_range 1 5))
        (fun (events, extra) ->
          let step (owing, owed, hung, closes) event =
            let possible = match event with Node.Owing.Asked -> not hung | Answered -> owed > 0 | Hung_up -> not hung in
            match possible with
            | false -> (owing, owed, hung, closes)
            | true ->
                let owing, verdict = Node.Owing.step owing event in
                let owed = match event with Asked -> owed + 1 | Answered -> owed - 1 | Hung_up -> owed in
                let hung = hung || event = Hung_up in
                let closes = match verdict with Node.Owing.Close -> closes + 1 | Keep -> closes in
                if closes <> Bool.to_int (hung && owed = 0) then Test.fail_reportf "closed %d times, %d owed" closes owed;
                (owing, owed, hung, closes)
          in
          let _, owed, _, closes =
            let ran = List.fold_left step (Node.Owing.fresh, 0, false, 0) (events @ [ Hung_up ]) in
            let _, owed, _, _ = ran in
            List.fold_left step ran (List.init (owed + extra) (Fun.const Node.Owing.Answered))
          in
          owed = 0 && closes = 1);
      Test.make ~name:"a core is given up exactly when it missed two looks in a row while a call waited" ~count:(Pbt.count 1000)
        ~print:Print.(list print_look)
        Gen.(list_size (int_range 0 20) (oneof_list [ Node.Hearing.Nothing_awaited; There; Mute; Mute ]))
        (fun looks ->
          let _, _ =
            List.fold_left
              (fun (hearing, missed) look ->
                let hearing, verdict = Node.Hearing.step hearing look in
                let missed = match look with Node.Hearing.Mute -> missed + 1 | Nothing_awaited | There -> 0 in
                let wanted = match missed with 0 -> Node.Hearing.Wait | 1 -> Look_again | _ -> Give_up in
                if verdict <> wanted then Test.fail_reportf "after %d misses" missed;
                (hearing, match verdict with Give_up -> 0 | Wait | Look_again -> missed))
              (Node.Hearing.fresh, 0) looks
          in
          true);
    ]
