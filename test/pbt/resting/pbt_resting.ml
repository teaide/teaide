open QCheck2

let standing = Gen.oneof_weighted [ (12, Gen.pure Resting.Standing.Idle); (1, Gen.oneof_list Resting.Standing.[ Watched; Working; Reachable ]) ]
let digits = "0123456789abcdef"
let token = Gen.string_size ~gen:(Gen.map (String.get digits) (Gen.int_range 0 15)) (Gen.pure 64)
let port = Gen.int_range 1024 65535

let () =
  Pbt.run
    [
      Test.make ~name:"a core rests exactly after its looks in a row all found it idle" (Gen.list_size (Gen.int_range 0 200) standing) (fun seen ->
          ignore
            (List.fold_left
               (fun (quiet, row) now ->
                 let quiet, verdict = Resting.Quiet.step quiet now in
                 let row = match now with Resting.Standing.Idle -> row + 1 | Watched | Working | Reachable -> 0 in
                 match (verdict, row = Resting.Quiet.looks) with
                 | Resting.Quiet.Rest, true -> (quiet, 0)
                 | Keep, false -> (quiet, row)
                 | Rest, false -> Test.fail_reportf "rested after %d idle looks" row
                 | Keep, true -> Test.fail_reportf "kept after %d idle looks" row)
               (Resting.Quiet.fresh, 0) seen);
          true);
      Test.make ~name:"a seat handed over is taken once, the same, from a file only its owner reads" (Gen.pair port token) (fun (port, token) ->
          let seat = Result.get_ok (Resting.Seat.make ~port ~token) in
          let path = Resting.Seat.hand ~folder:(Filename.get_temp_dir_name ()) ~name:(Printf.sprintf "pbt-%d" (Unix.getpid ())) seat in
          let kept = (Unix.stat path).st_perm in
          Unix.putenv Resting.Seat.variable path;
          let first = Resting.Seat.taken () in
          let second = Resting.Seat.taken () in
          kept = 0o600 && first = Some seat && second = None && not (Sys.file_exists path));
      Test.make ~name:"a port or a token that no core could have made is no seat"
        (Gen.oneof [ Gen.pair (Gen.oneof [ Gen.int_range (-5) 1023; Gen.int_range 65536 90000 ]) token; Gen.pair port (Gen.string_size ~gen:Gen.printable (Gen.int_range 0 63)) ])
        (fun (port, token) -> Result.is_error (Resting.Seat.make ~port ~token));
    ]
