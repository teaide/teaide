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
      Test.make ~name:"the same release and protocol on both sides always connect" ~count:(Pbt.count 300) ~print:print_side side (fun side ->
          Skew.between ~mac:side ~app:side = Matched);
      Test.make ~name:"only the same release and protocol connect" ~count:(Pbt.count 1000) ~print:print_sides (Gen.pair side side) (fun (mac, app) ->
          (Skew.between ~mac ~app = Matched) = (mac = app));
      Test.make ~name:"a newer Mac beside an older app says This app is older, an older Mac says Your Mac's TeaIDE is older, by major, minor and patch as numbers"
        ~count:(Pbt.count 1000)
        ~print:(fun (mac, app, protocol) -> Printf.sprintf "Mac %s, app %s, v%d" (written mac) (written app) protocol)
        (Gen.triple numbered numbered protocol)
        (fun (mac, app, protocol) ->
          let expected : Skew.t = match Stdlib.compare mac app with 0 -> Matched | order when order < 0 -> Mac_older | _ -> App_older in
          Skew.between ~mac:{ release = written mac; protocol } ~app:{ release = written app; protocol } = expected);
      Test.make ~name:"between the same release, the side with the lower protocol is the older one" ~count:(Pbt.count 300)
        ~print:(fun (release, mac, app) -> Printf.sprintf "%S, Mac v%d, app v%d" release mac app)
        (Gen.triple release protocol protocol)
        (fun (release, mac, app) ->
          let expected : Skew.t = match Int.compare mac app with 0 -> Matched | order when order < 0 -> Mac_older | _ -> App_older in
          Skew.between ~mac:{ release; protocol = mac } ~app:{ release; protocol = app } = expected);
      Test.make ~name:"swapping the Mac and the app swaps which side is older" ~count:(Pbt.count 1000) ~print:print_sides (Gen.pair side side) (fun (mac, app) ->
          let swapped : Skew.t -> Skew.t = function Matched -> Matched | Mac_older -> App_older | App_older -> Mac_older in
          Skew.between ~mac:app ~app:mac = swapped (Skew.between ~mac ~app));
      Test.make ~name:"older is transitive: a side older than one older than a third is older than the third" ~count:(Pbt.count 1000)
        ~print:(fun (one, two, three) -> String.concat ", " (List.map print_side [ one; two; three ]))
        (Gen.triple side side side)
        (fun (one, two, three) ->
          match (Skew.between ~mac:one ~app:two, Skew.between ~mac:two ~app:three) with
          | Mac_older, Mac_older -> Skew.between ~mac:one ~app:three = Mac_older
          | (Matched | Mac_older | App_older), _ -> true);
      Test.make ~name:"0.1.10 is newer than 0.1.9, and 1.0.0 newer than 0.99.99" ~count:1 (Gen.pure ()) (fun () ->
          Skew.between ~mac:{ release = "0.1.10"; protocol = Skew.protocol } ~app:{ release = "0.1.9"; protocol = Skew.protocol } = App_older
          && Skew.between ~mac:{ release = "0.99.99"; protocol = Skew.protocol } ~app:{ release = "1.0.0"; protocol = Skew.protocol } = Mac_older);
    ]
