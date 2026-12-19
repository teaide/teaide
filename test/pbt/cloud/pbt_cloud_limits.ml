open QCheck2

let within admitted ~rate ~burst =
  List.for_all
    (fun (from, _) ->
      List.for_all
        (fun (until, _) ->
          let spent = List.fold_left (fun sum (at, cost) -> match at >= from && at <= until with true -> sum +. cost | false -> sum) 0. admitted in
          until < from || spent <= burst +. (rate *. (until -. from)) +. 1e-6)
        admitted)
    admitted

let bucket =
  Test.make ~name:"a bucket never admits more than its burst plus its rate over any window" ~count:(Pbt.count 300)
    Gen.(triple (int_range 10 2000) (int_range 1 30) (list_size (int_range 1 60) (pair (int_range 0 1500) (int_range 1 4))))
    (fun (every, burst, calls) ->
      let budget = Cloud_server.Limit.every (Duration.of_ms every) ~burst in
      let _, _, admitted =
        List.fold_left
          (fun (bucket, now, admitted) (gap, cost) ->
            let now = now +. Duration.to_seconds (Duration.of_ms gap) and cost = float_of_int cost in
            match Cloud_server.Limit.take budget bucket ~now ~cost with
            | Taken bucket -> (bucket, now, (now, cost) :: admitted)
            | Short { retry_after } ->
                (match Duration.to_ms retry_after > 0 with true -> () | false -> Test.fail_report "a refusal says to wait");
                (bucket, now, admitted))
          (Cloud_server.Limit.full budget ~now:0., 0., [])
          calls
      in
      within admitted ~rate:budget.rate ~burst:budget.burst)

let peers = [| "10.0.0.1:4000"; "10.0.0.2:4000"; "203.0.113.9:51000"; "2001:db8:0:1::5:4000"; "2001:db8:0:2::5:4000"; "::ffff:198.51.100.7:80" |]

let gate =
  Test.make ~name:"the gate holds at most its clients' buckets, and a client gets at most its rate over any window (twice it once crowded out)"
    ~count:(Pbt.count 300)
    Gen.(
      pair (int_range 1 8)
        (list_size (int_range 1 120) (triple (oneof_list [ 0; 10; 50; 2500 ]) (int_range 0 (Array.length peers - 1)) (oneof_list Cloud_server.Gate.[ Starting; Asking ]))))
    (fun (clients, calls) ->
      let starting = Cloud_server.Limit.every (Duration.of_seconds 2.) ~burst:3 and asking = Cloud_server.Limit.every (Duration.of_seconds 1.) ~burst:4 in
      let budget = function Cloud_server.Gate.Starting -> starting | Asking -> asking in
      let _, _, admitted, held =
        List.fold_left
          (fun (gate, now, admitted, held) (gap, peer, kind) ->
            let now = now +. Duration.to_seconds (Duration.of_ms gap) in
            let gate, verdict = Cloud_server.Gate.take gate ~now (Cloud_server.Gate.client ~peer:peers.(peer) ~forwarded:None) kind in
            let admitted = match verdict with Admitted -> ((peer, kind), (now, 1.)) :: admitted | Refused _ -> admitted in
            (gate, now, admitted, Cloud_server.Gate.tracked gate :: held))
          (Cloud_server.Gate.empty { starting; asking; clients }, 0., [], [])
          calls
      in
      let keys = List.sort_uniq compare (List.map (fun (_, peer, kind) -> (peer, kind)) calls) in
      let crowded = match List.length keys <= clients with true -> 1. | false -> 2. in
      List.for_all (fun tracked -> tracked <= clients) held
      && List.for_all
           (fun (peer, kind) ->
             let budget = budget kind in
             within
               (List.filter_map (fun (key, call) -> match key = (peer, kind) with true -> Some call | false -> None) admitted)
               ~rate:(crowded *. budget.rate) ~burst:(crowded *. budget.burst))
           keys)

let addresses =
  let cases =
    [
      ("10.0.0.1:4000", None, "10.0.0.1:5000", None, `Same);
      ("10.0.0.1:4000", None, "10.0.0.2:4000", None, `Apart);
      ("2001:db8:0:1::5:4000", None, "2001:db8:0:1:ffff::9:4000", None, `Same);
      ("2001:db8:0:1::5:4000", None, "2001:db8:0:2::5:4000", None, `Apart);
      ("::ffff:198.51.100.7:80", None, "198.51.100.7:81", None, `Same);
      ("127.0.0.1:1", Some "198.51.100.7", "198.51.100.7:9", None, `Same);
      ("127.0.0.1:1", Some "203.0.113.1, 198.51.100.7", "198.51.100.7:9", None, `Same);
      ("127.0.0.1:1", Some "198.51.100.7", "127.0.0.1:2", Some "198.51.100.8", `Apart);
      ("10.0.0.1:4000", Some "198.51.100.7", "10.0.0.1:4001", None, `Same);
      ("10.0.0.1:4000", Some "198.51.100.7", "198.51.100.7:1", None, `Apart);
    ]
  in
  Test.make ~name:"a client is its address, an IPv6 address's /64, or the proxy's header only when the peer is 127.0.0.1" ~count:1
    (Gen.return ()) (fun () ->
      List.for_all
        (fun (first, first_forwarded, second, second_forwarded, expected) ->
          let one = Cloud_server.Limit.every (Duration.of_seconds 3600.) ~burst:1 in
          let gate = Cloud_server.Gate.empty { starting = one; asking = one; clients = 8 } in
          let gate, _ = Cloud_server.Gate.take gate ~now:0. (Cloud_server.Gate.client ~peer:first ~forwarded:first_forwarded) Asking in
          match (Cloud_server.Gate.take gate ~now:0. (Cloud_server.Gate.client ~peer:second ~forwarded:second_forwarded) Asking, expected) with
          | (_, Refused _), `Same | (_, Admitted), `Apart -> true
          | (_, Admitted), `Same | (_, Refused _), `Apart -> Test.fail_reportf "%s (%s) and %s (%s)" first (Option.value ~default:"" first_forwarded) second (Option.value ~default:"" second_forwarded))
        cases)

(** One thing a core or a flood does to the sign-ins under way. *)
type step = Start | Cancel of int | Poll of int | Wait of float

let capped =
  Test.make ~name:"sign-ins under way never pass the cap; a start is refused only when the cap is alive, and a refusal drops none" ~count:(Pbt.count 300)
    Gen.(
      pair (int_range 1 5)
        (list_size (int_range 1 60)
           (oneof_weighted
              [ (6, return Start); (1, map (fun n -> Cancel n) (int_range 0 9)); (1, map (fun n -> Poll n) (int_range 0 9)); (2, map (fun s -> Wait s) (oneof_list [ 1.; 60.; 300.; 901. ])) ])))
    (fun (most, steps) ->
      let ok = ref true in
      let expect holds = ok := !ok && holds in
      let alive model ~now = List.filter (fun (_, _, until) -> until > now) model in
      let _, _, _ =
        List.fold_left
          (fun (t, now, model) step ->
            let model = alive model ~now in
            let t, now, model =
              match step with
              | Wait seconds -> (t, now +. seconds, model)
              | Start -> (
                  match Cloud_server.Sign_ins.start t ~now ~random:Cloud_seal.Entropy.octets (With Github) with
                  | Ok (next, pending, poll) ->
                      expect (List.length model < most);
                      (next, now, model @ [ (pending.page, poll, pending.until) ])
                  | Error (`Problem (Cloud_wire.Problem.Sign_ins_full { retry_after })) ->
                      expect (List.length model = most);
                      expect (Float.abs (retry_after -. (List.fold_left (fun soonest (_, _, until) -> Float.min soonest until) infinity model -. now)) < 1e-6);
                      (t, now, model)
                  | Error (`Problem _) ->
                      expect false;
                      (t, now, model))
              | Cancel n ->
                  Option.fold ~none:(t, now, model)
                    ~some:(fun (page, poll, _) -> (Cloud_server.Sign_ins.cancel t poll, now, List.filter (fun (other, _, _) -> not (Cloud_server.Sign_ins.Page.equal other page)) model))
                    (List.nth_opt model n)
              | Poll n -> Option.fold ~none:(t, now, model) ~some:(fun (_, poll, _) -> (fst (Cloud_server.Sign_ins.poll t ~now poll), now, model)) (List.nth_opt model n)
            in
            let held = Cloud_server.Sign_ins.held t in
            expect (List.length held <= most);
            expect
              (List.for_all
                 (fun (page, _, _) -> List.exists (fun (pending : Cloud_server.Sign_ins.pending) -> Cloud_server.Sign_ins.Page.equal pending.page page) held)
                 (alive model ~now));
            (t, now, model))
          (Cloud_server.Sign_ins.empty ~most, 1000., [])
          steps
      in
      !ok)

let served =
  Test.make ~name:"the handler answers a flood with 429 and Retry-After per client, and a full table of sign-ins with 503" ~count:1 (Gen.return ())
    (fun () ->
      let store = Result.get_ok (Cloud_server.Store.open_ (Filename.temp_file "teaide-cloud-limits" ".sqlite")) in
      let path = Filename.temp_file "teaide-cloud-limits" ".json" in
      Out_channel.with_open_text path (fun channel -> output_string channel {|{ "github": { "client_id": "id", "client_secret": "secret" } }|});
      let config = Result.get_ok (Cloud_server.Config.read ~path ~base:"http://127.0.0.1:1" ~local:No_local) in
      let two = Cloud_server.Limit.every (Duration.of_seconds 60.) ~burst:2 in
      let handler =
        Cloud_server.Service.handler store config { Cloud_server.Service.launch with callers = { starting = two; asking = two; clients = 64 }; pending = 1 } ~idle:60.
      in
      let start forwarded =
        let request = Dream.request ~method_:`POST ~target:"/sign-in/start" ~headers:[ ("X-Forwarded-For", forwarded) ] (Yojson.Safe.to_string (Cloud_wire.Pending.way_to_json (With Github))) in
        let response = Dream.test handler request in
        (Status.of_code (Dream.status_to_int (Dream.status response)), Dream.header response "Retry-After", Lwt_main.run (Dream.body response))
      in
      let named status = Status.of_named status in
      let first = start "198.51.100.1" and full = start "198.51.100.1" and flooded = start "198.51.100.1" and other = start "198.51.100.2" in
      let said (status, retry, body) = Printf.sprintf "%d %s %s" (Status.code status) (Option.value ~default:"-" retry) body in
      match (first, full, flooded, other) with
      | (ok, None, _), (unavailable, Some _, full_body), (limited, Some wait, limited_body), (other_unavailable, Some _, _)
        when ok = named Success && unavailable = named Unavailable && limited = named Too_many_requests && other_unavailable = named Unavailable
             && int_of_string wait >= 1
             && Result.is_ok (Result.bind (Result.map_error (fun (`Cloud_wire _) -> ()) (Cloud_wire.Problem.of_json (Yojson.Safe.from_string full_body))) (function Cloud_wire.Problem.Sign_ins_full _ -> Ok () | _ -> Error ()))
             && Result.is_ok (Result.bind (Result.map_error (fun (`Cloud_wire _) -> ()) (Cloud_wire.Problem.of_json (Yojson.Safe.from_string limited_body))) (function Cloud_wire.Problem.Rate_limited _ -> Ok () | _ -> Error ())) ->
          true
      | _ -> Test.fail_reportf "%s; %s; %s; %s" (said first) (said full) (said flooded) (said other))

let () = Pbt.run [ bucket; gate; addresses; capped; served ]
