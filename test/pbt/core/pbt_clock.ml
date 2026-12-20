open QCheck2

(** What reaches a widget's clock: a tick from a page at a moment, with whether anyone sees the widget, or the tick
    let in being taken. *)
type happening = Tick of { after : int; sight : Protocol.visibility } | Taken

let happening =
  Gen.(
    oneof_weighted
      [
        (5, map2 (fun after sight -> Tick { after; sight }) (int_range 0 120) (oneof_weighted [ (4, return Protocol.Shown); (1, return Protocol.Hidden) ]));
        (2, return Taken);
      ])

let print_happening = function
  | Tick { after; sight = Shown } -> Printf.sprintf "tick +%d ms, shown" after
  | Tick { after; sight = Hidden } -> Printf.sprintf "tick +%d ms, hidden" after
  | Taken -> "taken"

let paced happenings =
  let rec ran clock at last busy = function
    | [] -> true
    | Taken :: rest -> ran (Widgets.Clock.taken clock) at last false rest
    | Tick { after; sight } :: rest -> (
        let at = at +. (Float.of_int after /. 1000.) in
        match Widgets.Clock.ticked clock ~sight ~at with
        | Held _ -> ran clock at last busy rest
        | Let_in clock ->
            sight = Shown && (not busy)
            && Option.fold ~none:true ~some:(fun last -> at -. last >= Duration.to_seconds (Duration.of_ms Widgets.Clock.fastest)) last
            && ran clock at (Some at) true rest)
  in
  ran Widgets.Clock.idle 1000. None false happenings

let interval_of source =
  let main = { Value.module_name = "Clocked"; name = "main" } in
  let modules =
    Result.get_ok
      (Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure)
         [ ("Action", Widgets.Library.action); ("Bus", Widgets.Library.bus); ("Widget", Widgets.Library.widget); ("Clocked", source) ]
         ~entries:[ main ])
  in
  let live, _ = Result.get_ok (Live.started (Interp.load ~budget:(Each 5_000_000) modules) main) in
  match Result.map Widgets.Host.displayed (Live.drawn live) with
  | Ok (Ok (`List [ `String "Ticks"; `Assoc fields ])) -> List.assoc_opt "every" fields
  | Ok (Ok _ | Error _) | Error _ -> None

let clocked call =
  String.concat "\n"
    [
      "module Clocked exposing (main)";
      "";
      "import Live";
      "import Widget";
      "";
      "";
      "main =";
      "    Live.program";
      "        { init = ( 0, Cmd.none )";
      "        , update = \\_ ticks -> ( ticks + 1, Cmd.none )";
      "        , view = \\ticks -> " ^ call ^ " (Widget.text (String.fromInt ticks))";
      "        , subscriptions = \\_ -> Sub.none";
      "        }";
      "";
    ]

let () =
  Pbt.run
    [
      Test.make ~name:"an interval a widget asks for is never under the fastest the core lets in" ~count:(Pbt.count 500) ~print:string_of_int
        Gen.(oneof [ int_range (-1000) 1000; int ])
        (fun asked ->
          let bounded = Widgets.Clock.interval asked in
          bounded >= Widgets.Clock.fastest && (asked < Widgets.Clock.fastest || bounded = asked));
      Test.make
        ~name:
          "ticks are let in only while someone sees the widget, at least the fastest interval apart, and never while the \
           one before is still being taken"
        ~count:(Pbt.count 300)
        ~print:(fun happenings -> String.concat "; " (List.map print_happening happenings))
        Gen.(list_size (int_range 0 60) happening)
        paced;
      Test.make ~name:"ticks 7 ms and then 26 ms after the last one let in are never let in under 33 ms, however the moments round (PBT_SEED=83849972)"
        ~count:1
        Gen.(
          return
            (List.init 33 (fun _ -> Tick { after = 0; sight = Shown })
            @ [ Taken; Tick { after = 0; sight = Shown }; Tick { after = 0; sight = Shown }; Taken; Tick { after = 7; sight = Shown }; Tick { after = 26; sight = Shown } ]))
        paced;
      Test.make ~name:"a widget's clock is drawn with its interval, bounded below at 33 ms by Widget.every; Widget.onFrame is every 33 ms"
        ~count:(Pbt.count 20) ~print:string_of_int
        Gen.(int_range (-50) 2000)
        (fun asked ->
          interval_of (clocked (Printf.sprintf "Widget.every (%d) ()" asked)) = Some (`Int (max 33 asked))
          && interval_of (clocked "Widget.onFrame ()") = Some (`Int 33));
    ]
