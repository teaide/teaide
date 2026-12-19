open QCheck2

let () =
  Pbt.run
    [
      Test.make ~name:"a span keeps its milliseconds, through seconds and through the wire, and is never negative" ~count:(Pbt.count 500)
        ~print:string_of_int
        Gen.(int_range (-100_000) 10_000_000)
        (fun ms ->
          let span = Duration.of_ms ms in
          Duration.to_ms span = max 0 ms
          && Duration.to_ms (Duration.of_seconds (Duration.to_seconds span)) = Duration.to_ms span
          && Duration.to_ms (Duration.of_json (Duration.to_json span)) = Duration.to_ms span);
      Test.make ~name:"spans add up, and the later of two compares above the earlier" ~count:(Pbt.count 500)
        ~print:(fun (a, b) -> Printf.sprintf "%d %d" a b)
        Gen.(pair (int_range 0 1_000_000) (int_range 0 1_000_000))
        (fun (a, b) ->
          Duration.to_ms (Duration.add (Duration.of_ms a) (Duration.of_ms b)) = a + b
          && Int.compare a b = Duration.compare (Duration.of_ms a) (Duration.of_ms b)
          && Duration.to_ms (Duration.between 1000. (1000. +. (float_of_int b /. 1000.))) = b);
      Test.make ~name:"a span said for people reads back as its milliseconds" ~count:(Pbt.count 500) ~print:string_of_int
        Gen.(int_range 0 10_000_000)
        (fun ms ->
          Scanf.sscanf (Duration.said (Duration.of_ms ms)) "%d %s" (fun number unit ->
              number * (match unit with "min" -> 60_000 | "s" -> 1000 | _ -> 1) = ms));
      Test.make ~name:"a moment keeps its milliseconds through the wire, and a span before it is the span since" ~count:(Pbt.count 500)
        ~print:(fun (at, back) -> Printf.sprintf "%d %d" at back)
        Gen.(pair (int_range 0 4_000_000_000_000) (int_range 0 1_000_000))
        (fun (at, back) ->
          let moment = Instant.of_seconds (float_of_int at /. 1000.) in
          Instant.to_ms moment = at
          && Instant.to_ms (Instant.of_json (Instant.to_json moment)) = at
          && Duration.to_ms (Instant.since (Instant.before moment (Duration.of_ms back)) moment) = min at back);
    ]
