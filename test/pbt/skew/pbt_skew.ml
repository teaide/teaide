open QCheck2

let numbered = Gen.(triple (int_range 0 12) (int_range 0 12) (int_range 0 12))
let written (major, minor, patch) = Printf.sprintf "%d.%d.%d" major minor patch

let release =
  Gen.(
    oneof_weighted
      [
        (3, map written numbered);
        ( 1,
          map (String.concat ".")
            (list_size (int_range 1 4) (oneof [ map string_of_int (int_range 0 12); oneof_list [ "01"; "007"; "rc1"; "beta"; ""; "x" ] ])) );
      ])

let protocol = Gen.int_range 1 3
let side = Gen.map2 (fun release protocol -> { Skew.release; protocol }) release protocol
let print_side ({ release; protocol } : Skew.side) = Printf.sprintf "%S v%d" release protocol
let print_sides (mac, app) = "Mac " ^ print_side mac ^ ", app " ^ print_side app

let () =
  Pbt.run
    [
      Test.make ~name:"the same release and protocol on both sides always connect, with nothing to offer" ~count:(Pbt.count 300) ~print:print_side side (fun side ->
          Skew.between ~mac:side ~app:side = Speaks Same);
      Test.make ~name:"phone and Mac of any releases that speak one protocol always connect; only a different protocol refuses, naming the lower one"
        ~count:(Pbt.count 1000)
        ~print:(fun (app, mac, (app_v, mac_v)) -> Printf.sprintf "app %S v%d, Mac %S v%d" app app_v mac mac_v)
        (Gen.triple release release (Gen.pair protocol protocol))
        (fun (app, mac, (app_v, mac_v)) ->
          match (Int.compare mac_v app_v, Skew.between ~mac:{ release = mac; protocol = mac_v } ~app:{ release = app; protocol = app_v }) with
          | 0, Speaks _ -> true
          | order, Mac_older -> order < 0
          | order, App_older -> order > 0
          | _, Speaks _ -> false);
      Test.make ~name:"between one protocol, a newer Mac's release beside an older app's is App_behind, an older Mac's Mac_behind, by major, minor and patch as numbers"
        ~count:(Pbt.count 1000)
        ~print:(fun (mac, app, protocol) -> Printf.sprintf "Mac %s, app %s, v%d" (written mac) (written app) protocol)
        (Gen.triple numbered numbered protocol)
        (fun (mac, app, protocol) ->
          let expected : Skew.drift = match Stdlib.compare mac app with 0 -> Same | order when order < 0 -> Mac_behind | _ -> App_behind in
          Skew.between ~mac:{ release = written mac; protocol } ~app:{ release = written app; protocol } = Speaks expected);
      Test.make ~name:"swapping the Mac and the app swaps which side is older or behind" ~count:(Pbt.count 1000) ~print:print_sides (Gen.pair side side) (fun (mac, app) ->
          let swapped : Skew.t -> Skew.t = function
            | Speaks Same -> Speaks Same
            | Speaks App_behind -> Speaks Mac_behind
            | Speaks Mac_behind -> Speaks App_behind
            | Mac_older -> App_older
            | App_older -> Mac_older
          in
          Skew.between ~mac:app ~app:mac = swapped (Skew.between ~mac ~app));
      Test.make ~name:"an app of 0.1.3 reaches a Mac of 0.1.6 on the same protocol; 0.1.10 is newer than 0.1.9, 1.0.0 than 0.99.99" ~count:1 (Gen.pure ()) (fun () ->
          Skew.between ~mac:{ release = "0.1.6"; protocol = Skew.protocol } ~app:{ release = "0.1.3"; protocol = Skew.protocol } = Speaks App_behind
          && Skew.between ~mac:{ release = "0.1.10"; protocol = Skew.protocol } ~app:{ release = "0.1.9"; protocol = Skew.protocol } = Speaks App_behind
          && Skew.between ~mac:{ release = "0.99.99"; protocol = Skew.protocol } ~app:{ release = "1.0.0"; protocol = Skew.protocol } = Speaks Mac_behind);
    ]
