open QCheck2

let rec distinct (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `List items -> `List (List.map distinct items)
  | `Assoc members ->
      `Assoc
        (List.rev
           (List.fold_left
              (fun kept (key, value) -> if List.mem_assoc key kept then kept else (key, distinct value) :: kept)
              [] members))
  | scalar -> scalar

let row =
  Gen.map2
    (fun id label -> `List [ `String "Row"; `Assoc [ ("id", `String id); ("label", `String label) ] ])
    (Gen.string_size ~gen:(Gen.char_range 'a' 'e') (Gen.pure 2))
    Pbt.key

let rec mutant (json : Yojson.Safe.t) : Yojson.Safe.t Gen.t =
  let open Gen in
  let around items at inserted = List.filteri (fun i _ -> i < at) items @ inserted @ List.filteri (fun i _ -> i >= at) items in
  match json with
  | `List (_ :: _ as items) ->
      let size = List.length items in
      oneof_weighted
        [
          (3, map (fun items -> `List items) (flatten_list (List.map (fun item -> oneof_weighted [ (5, pure item); (1, mutant item) ]) items)));
          ( 2,
            map2
              (fun from into ->
                let rest = List.filteri (fun at _ -> at <> from mod size) items in
                `List (around rest (into mod size) [ List.nth items (from mod size) ]))
              nat nat );
          (1, map2 (fun at fresh -> `List (around items (at mod (size + 1)) [ fresh ])) nat row);
          (1, map (fun at -> `List (List.filteri (fun i _ -> i <> at mod size) items)) nat);
        ]
  | `Assoc members ->
      map
        (fun members -> distinct (`Assoc members))
        (flatten_list (List.map (fun (key, value) -> map (fun value -> (key, value)) (oneof_weighted [ (4, pure value); (1, mutant value) ])) members))
  | _ -> oneof [ pure json; map distinct Pbt.json; row ]

let start = Gen.map (fun rows -> `List [ `String "Stack"; `List rows ]) (Gen.list_size (Gen.int_range 0 5) row)

let rec applied (json : Yojson.Safe.t) path change : Yojson.Safe.t option =
  match (path, json) with
  | [], _ -> change json
  | `Int index :: rest, `List items when index >= 0 && index < List.length items ->
      Option.map
        (fun child -> `List (List.mapi (fun at item -> if at = index then child else item) items))
        (applied (List.nth items index) rest change)
  | `String key :: rest, `Assoc members when List.mem_assoc key members ->
      Option.map
        (fun child -> `Assoc (List.map (fun (label, value) -> if label = key then (label, child) else (label, value)) members))
        (applied (List.assoc key members) rest change)
  | _ -> None

let patched tree (edits : Yojson.Safe.t) =
  let edit tree (edit : Yojson.Safe.t) =
    match edit with
    | `Assoc fields -> (
        match List.map (fun name -> List.assoc_opt name fields) [ "path"; "set"; "at"; "removed"; "inserted" ] with
        | [ Some (`List path); Some value; None; None; None ] -> applied tree path (fun _ -> Some value)
        | [ Some (`List path); None; Some (`Int at); Some (`Int removed); Some (`List inserted) ] ->
            applied tree path (function
              | `List items -> Some (`List (List.filteri (fun i _ -> i < at) items @ inserted @ List.filteri (fun i _ -> i >= at + removed) items))
              | _ -> None)
        | _ -> None)
    | _ -> None
  in
  match edits with `List edits -> List.fold_left (fun tree change -> Option.bind tree (fun tree -> edit tree change)) (Some tree) edits | _ -> None

let surfaces = 3
let name surface = Protocol.Widget_id (Printf.sprintf "w%d" surface)
let index (Protocol.Widget_id key) = int_of_string (String.sub key 1 (String.length key - 1))

let steps =
  Gen.(
    list_size (int_range 1 60)
      (oneof_weighted
         [
           (4, map (fun surface -> `Publish surface) (int_bound (surfaces - 1)));
           (5, pure `Deliver);
           (3, map (fun surface -> `Paint surface) (int_bound (surfaces - 1)));
           (1, map2 (fun surface offset -> `Stale (surface, offset)) (int_bound (surfaces - 1)) (int_range (-3) 3));
           (2, map (fun surface -> `Show surface) (int_bound (surfaces - 1)));
           (1, map (fun surface -> `Hide surface) (int_bound (surfaces - 1)));
           (1, map (fun surface -> `Behind surface) (int_bound (surfaces - 1)));
           (1, pure `Reconnect);
         ]))

let print (plan, seed) =
  Printf.sprintf "seed %d: %s" seed
    (String.concat " "
       (List.map
          (function
            | `Publish s -> Printf.sprintf "publish%d" s
            | `Deliver -> "deliver"
            | `Paint s -> Printf.sprintf "paint%d" s
            | `Stale (s, offset) -> Printf.sprintf "stale%d(%+d)" s offset
            | `Show s -> Printf.sprintf "show%d" s
            | `Hide s -> Printf.sprintf "hide%d" s
            | `Behind s -> Printf.sprintf "behind%d" s
            | `Reconnect -> "reconnect")
          plan))

(** Whether a surface's latest frame shows its model, or the model moved on and the host has yet to draw it. *)
type drawing = Drawn | Behind

(** The kernel's display and the compositor the test plays on one socket. *)
type world = {
  display : Display.t;
  latest : Yojson.Safe.t option array;
  drawing : drawing array;
  held : (int * Yojson.Safe.t) option array;
  sight : Protocol.visibility array;
  wire : Protocol.reply Queue.t;
  mutable session : Display.session;
  unacked : int list array;
  mutable trouble : string list;
}

let socket world = Display.attach world.display ~send:(fun reply -> Queue.push reply world.wire; Lwt.return_unit) ()

let sending world change =
  let before = Queue.length world.wire in
  change ();
  List.iteri
    (fun at reply ->
      match reply with
      | Protocol.Display_frame { surface; version; _ } when at >= before ->
          let s = index surface in
          world.unacked.(s) <- version :: world.unacked.(s);
          if List.length world.unacked.(s) > 1 then
            world.trouble <- Printf.sprintf "w%d has frames %s unacknowledged" s (String.concat ", " (List.map string_of_int world.unacked.(s))) :: world.trouble
      | _ -> ())
    (List.of_seq (Queue.to_seq world.wire))

let acknowledged world s version =
  if List.mem version world.unacked.(s) then world.unacked.(s) <- List.filter (( <> ) version) world.unacked.(s);
  sending world (fun () -> Display.acked world.session [ { surface = name s; version } ])

let delivered world =
  Option.iter
    (function
      | Protocol.Display_frame { surface; version; base; edits } -> (
          let s = index surface in
          let from = match (base, world.held.(s)) with 0, _ -> Some `Null | base, Some (have, tree) when have = base -> Some tree | _ -> None in
          match Option.bind from (fun tree -> patched tree edits) with
          | Some tree -> world.held.(s) <- Some (version, tree)
          | None -> world.trouble <- Printf.sprintf "a frame of w%d from %d that the compositor cannot apply" s base :: world.trouble)
      | _ -> ())
    (Queue.take_opt world.wire)

let drained world =
  for _ = 1 to 4 do
    while not (Queue.is_empty world.wire) do
      delivered world
    done;
    Array.iteri (fun s held -> Option.iter (fun (version, _) -> acknowledged world s version) held) world.held
  done

let played (plan, seed) =
  let random = Random.State.make [| seed |] in
  let display = Display.create () in
  let wire = Queue.create () in
  let world =
    {
      display;
      latest = Array.make surfaces None;
      drawing = Array.make surfaces Drawn;
      held = Array.make surfaces None;
      sight = Array.make surfaces Protocol.Hidden;
      wire;
      session = Display.attach display ~send:(fun reply -> Queue.push reply wire; Lwt.return_unit) ();
      unacked = Array.make surfaces [];
      trouble = [];
    }
  in
  List.iter
    (function
      | `Publish s ->
          let tree = Gen.generate1 ~rand:random (mutant (Option.value ~default:(Gen.generate1 ~rand:random start) world.latest.(s))) in
          world.latest.(s) <- Some tree;
          world.drawing.(s) <- Drawn;
          sending world (fun () -> ignore (Display.publish display (name s) tree))
      | `Deliver -> delivered world
      | `Paint s -> Option.iter (fun (version, _) -> acknowledged world s version) world.held.(s)
      | `Stale (s, offset) ->
          let version = Option.fold ~none:offset ~some:(fun (version, _) -> version + offset) world.held.(s) in
          if not (List.mem version world.unacked.(s)) then sending world (fun () -> Display.acked world.session [ { surface = name s; version } ])
      | `Show s ->
          world.sight.(s) <- Shown;
          sending world (fun () -> Display.seen world.session (name s) Shown)
      | `Hide s ->
          world.sight.(s) <- Hidden;
          sending world (fun () -> Display.seen world.session (name s) Hidden)
      | `Behind s ->
          world.drawing.(s) <- Behind;
          sending world (fun () -> Display.behind display (name s))
      | `Reconnect ->
          Display.detach world.session;
          Queue.clear wire;
          Array.fill world.unacked 0 surfaces [];
          world.session <- socket world;
          sending world (fun () ->
              Display.held world.session
                (List.filter_map (fun s -> Option.map (fun (have, _) -> ({ surface = name s; have } : Protocol.held)) world.held.(s)) (List.init surfaces Fun.id));
              Array.iteri (fun s sight -> match sight with Protocol.Shown -> Display.seen world.session (name s) Shown | Hidden -> ()) world.sight))
    plan;
  world

let untroubled world = world.trouble = [] || Test.fail_reportf "%s" (String.concat "; " (List.rev world.trouble))
let plans = Gen.pair steps (Gen.int_bound 1_000_000)

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"no surface ever has two frames unacknowledged, whatever acks arrive and in whatever order" ~count ~print plans (fun plan ->
          untroubled (played plan));
      Test.make ~name:"a surface withheld from a compositor (the owner's sheet from a guest) never reaches it, whatever is published, shown or held"
        ~count ~print plans (fun (plan, seed) ->
          let random = Random.State.make [| seed |] in
          let display = Display.create () in
          let wire = Queue.create () in
          let guest =
            Display.attach display
              ~reaches:(fun surface -> match index surface with 0 -> Display.Withheld | _ -> Display.Sent)
              ~send:(fun reply -> Queue.push reply wire; Lwt.return_unit)
              ()
          in
          List.iter
            (function
              | `Publish s -> ignore (Display.publish display (name s) (Gen.generate1 ~rand:random start))
              | `Show s -> Display.seen guest (name s) Shown
              | `Hide s -> Display.seen guest (name s) Hidden
              | `Paint s | `Stale (s, _) -> Display.held guest [ { surface = name s; have = 0 } ]
              | `Behind s -> Display.behind display (name s)
              | `Deliver | `Reconnect -> ())
            plan;
          let leaked = Queue.fold (fun found reply -> match reply with Protocol.Display_frame { surface; _ } when index surface = 0 -> found + 1 | _ -> found) 0 wire in
          leaked = 0 || Test.fail_reportf "%d frames of the withheld surface reached the guest" leaked);
      Test.make ~name:"once acks come back, every shown surface drawn from its model holds its latest tree" ~count ~print plans (fun plan ->
          let world = played plan in
          drained world;
          List.for_all
            (fun s ->
              match (world.drawing.(s), world.sight.(s), world.latest.(s), world.held.(s)) with
              | Behind, _, _, _ -> true
              | Drawn, Protocol.Shown, Some tree, Some (_, held) ->
                  Yojson.Safe.equal tree held
                  || Test.fail_reportf "w%d holds %s, its latest is %s" s (Yojson.Safe.to_string held) (Yojson.Safe.to_string tree)
              | Drawn, Shown, Some _, None -> Test.fail_reportf "w%d is shown and was never sent its tree" s
              | Drawn, Shown, None, _ | Drawn, Hidden, _, _ -> true)
            (List.init surfaces Fun.id)
          && untroubled world);
      Test.make ~name:"a hidden surface is sent nothing" ~count ~print plans (fun plan ->
          let world = played plan in
          Display.seen world.session (name 0) Hidden;
          Queue.clear world.wire;
          ignore (Display.publish world.display (name 0) (`List [ `String "Text"; `String (print plan) ]));
          Queue.is_empty world.wire || Test.fail_reportf "%d frames for a hidden surface" (Queue.length world.wire));
      Test.make ~name:"a surface made visible is sent its current frame at once" ~count ~print plans (fun plan ->
          let world = played plan in
          drained world;
          sending world (fun () -> Display.seen world.session (name 1) Hidden);
          let tree = `List [ `String "Text"; `String (print plan) ] in
          let version = Display.publish world.display (name 1) tree in
          let before = Queue.length world.wire in
          sending world (fun () -> Display.seen world.session (name 1) Shown);
          Queue.length world.wire = before + 1
          && (delivered world;
              Option.fold ~none:false ~some:(fun (held_version, held) -> held_version = version && Yojson.Safe.equal held tree) world.held.(1))
          || Test.fail_reportf "showing w1 sent %d frames, and it holds %s" (Queue.length world.wire - before)
               (Option.fold ~none:"nothing" ~some:(fun (_, held) -> Yojson.Safe.to_string held) world.held.(1)));
      Test.make ~name:"a surface whose model moved on is sent nothing when shown until it is drawn again, then its new tree once"
        ~count
        ~print:(fun (plan, redrawn) -> Printf.sprintf "%s, %s" (print plan) (match redrawn with `Same -> "drawn the same" | `Changed -> "drawn anew"))
        (Gen.pair plans (Gen.oneof_list [ `Same; `Changed ]))
        (fun (plan, redrawn) ->
          let world = played plan in
          drained world;
          sending world (fun () -> Display.seen world.session (name 2) Hidden);
          let old = `List [ `String "Text"; `String "before" ] in
          ignore (Display.publish world.display (name 2) old);
          Display.behind world.display (name 2);
          let before = Queue.length world.wire in
          sending world (fun () -> Display.seen world.session (name 2) Shown);
          let withheld = Queue.length world.wire - before in
          let tree = match redrawn with `Same -> old | `Changed -> `List [ `String "Text"; `String (print plan) ] in
          sending world (fun () -> ignore (Display.publish world.display (name 2) tree));
          let sent = Queue.length world.wire - before in
          while not (Queue.is_empty world.wire) do
            delivered world
          done;
          (withheld = 0 && sent = 1 && Option.fold ~none:false ~some:(fun (_, held) -> Yojson.Safe.equal held tree) world.held.(2) && untroubled world)
          || Test.fail_reportf "%d frames while behind, %d once drawn, and it holds %s" withheld sent
               (Option.fold ~none:"nothing" ~some:(fun (_, held) -> Yojson.Safe.to_string held) world.held.(2)));
      Test.make ~name:"a lane sends nothing while a frame is on its way, and a stale ack keeps it on its way" ~count
        ~print:(fun (versions, stale) -> Printf.sprintf "versions %s, stale %d" (String.concat "," (List.map string_of_int versions)) stale)
        Gen.(pair (list_size (int_range 1 8) (int_range 1 50)) (int_range 0 60))
        (fun (versions, stale) ->
          List.for_all Fun.id
            (snd
               (List.fold_left
                  (fun (lane, checks) version ->
                    let lane, frame = Display.Lane.next ~latest:(Some (version, version)) lane in
                    match frame with
                    | None -> (lane, (Display.Lane.painted lane = version) :: checks)
                    | Some _ ->
                        let after, again = Display.Lane.next ~latest:(Some (version + 100, version + 100)) lane in
                        let kept = Display.Lane.acked (if stale = version then stale + 1 else stale) after in
                        let landed = Display.Lane.acked version kept in
                        ( landed,
                          (Option.is_none again
                          && Display.Lane.flying lane = Some version
                          && Display.Lane.flying kept = Some version
                          && Display.Lane.painted landed = version)
                          :: checks ))
                  (Display.Lane.seen Shown Display.Lane.empty, [])
                  versions)));
      Test.make ~name:"somebody looks exactly while an open session has asked for a surface; one that only listens does not count" ~count
        ~print:(fun steps -> String.concat " " (List.map (fun (step, at) -> Printf.sprintf "%s%d" (match step with `Listen -> "listen" | `Draw -> "draw" | `Leave -> "leave") at) steps))
        Gen.(list_size (int_range 0 20) (pair (oneof_list [ `Listen; `Draw; `Leave ]) (int_range 0 3)))
        (fun steps ->
          let display = Display.create () in
          let sessions = Array.init 4 (fun _ -> None) in
          List.for_all
            (fun (step, at) ->
              (match (step, sessions.(at)) with
              | `Listen, None -> sessions.(at) <- Some (Display.attach display ~send:(fun _ -> Lwt.return_unit) (), `Listens)
              | `Draw, Some (session, _) ->
                  Display.seen session (Widget_id "A") Shown;
                  sessions.(at) <- Some (session, `Draws)
              | `Leave, Some (session, _) ->
                  Display.detach session;
                  sessions.(at) <- None
              | `Listen, Some _ | (`Draw | `Leave), None -> ());
              Display.presence display
              = if Array.exists (function Some (_, `Draws) -> true | Some (_, `Listens) | None -> false) sessions then Attended else Unattended)
            steps);
    ]
