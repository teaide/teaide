open QCheck2

(** What happens next in a run: some seconds pass, then an agent signals or the watchdog looks. *)
type step = Signals of { after : float; agent : int; signal : Watch.signal } | Looks of { after : float }

(** One agent as the reference model keeps it. *)
type kept = { last : float; waiting : Protocol.agent_wait; person : bool; quiet : bool; gone : bool }

let agents = 3
let id index = Protocol.Agent_id ("a" ^ string_of_int index)

let signal =
  Gen.oneof_list
    Watch.[ Began Awaiting_model; Began (Awaiting_tool { tool = "shell" }); Began Own_work; Heard; Heard; Asked_person; Gone ]

let step =
  let open Gen in
  let after = map (fun tenths -> float_of_int tenths /. 10.) (int_range 0 1500) in
  oneof_weighted
    [
      (3, map3 (fun after agent signal -> Signals { after; agent; signal }) after (int_range 0 (agents - 1)) signal);
      (2, map (fun after -> Looks { after }) after);
    ]

let run = Gen.(pair (list_size (int_range 1 agents) (int_range 5 120)) (list_size (int_range 0 60) step))

let print (patiences, steps) =
  String.concat "; "
    (List.map string_of_int patiences
    @ List.map
        (function
          | Signals { after; agent; signal } ->
              Printf.sprintf "+%.1f a%d %s" after agent
                (match signal with
                | Began Awaiting_model -> "model"
                | Began (Awaiting_tool { tool }) -> tool
                | Began Own_work -> "own"
                | Heard -> "heard"
                | Asked_person -> "person"
                | Gone -> "gone")
          | Looks { after } -> Printf.sprintf "+%.1f look" after)
        steps)

let described = function
  | Watch.Went_quiet { agent = Agent_id key; minutes; waiting } ->
      Printf.sprintf "quiet %s %d %s" key minutes
        (match waiting with Awaiting_model -> "model" | Awaiting_tool { tool } -> tool | Own_work -> "own")
  | Came_back (Agent_id key) -> "back " ^ key

let played (patiences, steps) =
  let watched = List.length patiences in
  let patience index = Option.get (Watch.Patience.of_minutes (float_of_int (List.nth patiences index) /. 60.)) in
  let machine = ref (List.fold_left (fun t index -> Watch.watched t (id index) (patience index) ~at:0.) Watch.empty (List.init watched Fun.id)) in
  let model = ref (List.init watched (fun _ -> { last = 0.; waiting = Own_work; person = false; quiet = false; gone = false })) in
  let now = ref 0. in
  List.concat_map
    (fun step ->
      let after = match step with Signals { after; _ } | Looks { after } -> after in
      now := !now +. after;
      let got, expected =
        match step with
        | Signals { agent; signal; _ } when agent >= watched ->
            let t, transitions = Watch.signal !machine (id agent) ~at:!now signal in
            machine := t;
            (transitions, [])
        | Signals { agent; signal; _ } ->
            let t, transitions = Watch.signal !machine (id agent) ~at:!now signal in
            machine := t;
            let before = List.nth !model agent in
            let expected =
              match (before.gone, signal) with
              | true, _ | false, Gone -> []
              | false, (Began _ | Heard | Asked_person) -> if before.quiet then [ Watch.Came_back (id agent) ] else []
            in
            model :=
              List.mapi
                (fun index (kept : kept) ->
                  match (index = agent, kept.gone, signal) with
                  | false, _, _ | true, true, _ -> kept
                  | true, false, Gone -> { kept with gone = true }
                  | true, false, Began waiting -> { kept with last = !now; waiting; person = false; quiet = false }
                  | true, false, Heard -> { kept with last = !now; waiting = Own_work; person = false; quiet = false }
                  | true, false, Asked_person -> { kept with last = !now; waiting = Own_work; person = true; quiet = false })
                !model;
            (transitions, expected)
        | Looks _ ->
            let t, transitions = Watch.tick !machine ~now:!now in
            machine := t;
            let overdue index (kept : kept) =
              (not (kept.gone || kept.person || kept.quiet)) && !now -. kept.last >= Watch.Patience.seconds (patience index)
            in
            let expected =
              List.concat
                (List.mapi
                   (fun index (kept : kept) ->
                     match overdue index kept with
                     | false -> []
                     | true -> [ Watch.Went_quiet { agent = id index; minutes = int_of_float ((!now -. kept.last) /. 60.); waiting = kept.waiting } ])
                   !model)
            in
            model := List.mapi (fun index (kept : kept) -> match overdue index kept with false -> kept | true -> { kept with quiet = true }) !model;
            (transitions, expected)
      in
      [ (step, !now, List.sort compare (List.map described got), List.sort compare (List.map described expected)) ])
    steps

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"the watchdog reports exactly what the reference model of patience, people and signals says" ~count ~print run (fun run ->
          List.for_all
            (fun (_, at, got, expected) ->
              got = expected || Test.fail_reportf "at %.1f got [%s], expected [%s]" at (String.concat ", " got) (String.concat ", " expected))
            (played run));
      Test.make ~name:"an agent waiting for the person is never reported quiet, however long it waits" ~count ~print run (fun (patiences, steps) ->
          let waiting = List.map (fun index -> Signals { after = 0.; agent = index; signal = Asked_person }) (List.init (List.length patiences) Fun.id) in
          let looks = List.filter_map (function Looks _ as look -> Some look | Signals _ -> None) steps @ [ Looks { after = 86_400. } ] in
          List.for_all (fun (_, _, got, _) -> got = []) (played (patiences, waiting @ looks)));
      Test.make ~name:"each agent's journal alternates: quiet, back, quiet, never two of a kind in a row" ~count ~print run (fun run ->
          let journal = List.concat_map (fun (_, _, got, _) -> got) (played run) in
          List.for_all
            (fun index ->
              let key = "a" ^ string_of_int index in
              let mine = List.filter (fun line -> String.ends_with ~suffix:(" " ^ key) line || String.starts_with ~prefix:("quiet " ^ key ^ " ") line) journal in
              let rec alternates expect_quiet = function
                | [] -> true
                | line :: rest -> String.starts_with ~prefix:(if expect_quiet then "quiet" else "back") line && alternates (not expect_quiet) rest
              in
              alternates true mine)
            (List.init agents Fun.id));
      Test.make ~name:"patience is a positive, finite number of minutes" ~count:(Pbt.count 200)
        Gen.(float_range (-10.) 10.)
        (fun minutes ->
          match Watch.Patience.of_minutes minutes with
          | Some patience -> minutes > 0. && Watch.Patience.seconds patience = minutes *. 60.
          | None -> not (minutes > 0.));
    ]
