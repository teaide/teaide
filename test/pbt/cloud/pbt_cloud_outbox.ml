open QCheck2
open Cloud_wire

(** One step of a run: a stream's frame of so many octets, a stream's close, the link's own message, or a batch taken. *)
type step = Frame of int * int | Close of int | Own | Take of int

let id n = Option.get (Stream.Id.of_string (Printf.sprintf "s_%032x" n))
let peer = Device.Id.fresh Cloud_seal.Entropy.octets

let label : Link.Up.t -> string = function
  | Frame { data; _ } -> List.hd (String.split_on_char '.' data)
  | Open { stream; _ } -> "open " ^ Stream.Id.to_string stream
  | Close { stream } -> "close " ^ Stream.Id.to_string stream
  | Serve _ -> "serve"

let stream_of : Link.Up.t -> string option = function
  | Frame { stream; _ } | Close { stream } -> Some (Stream.Id.to_string stream)
  | Open _ | Serve _ -> None

let steps =
  Gen.(
    map List.concat
      (list_size (int_range 1 120)
         (oneof_weighted
            [
              (8, map2 (fun stream size -> [ Frame (stream, size) ]) (int_range 0 3) (oneof [ int_range 0 64; int_range 1000 16384 ]));
              (1, map2 (fun stream frames -> List.init frames (fun _ -> Frame (stream, 16))) (int_range 0 3) (int_range 1 (Cloud.Outbox.per_stream + 16)));
              (1, map (fun stream -> [ Close stream ]) (int_range 0 3));
              (1, pure [ Own ]);
              (3, map (fun bytes -> [ Take bytes ]) (oneof [ int_range 1 4096; int_range 16384 262144 ]));
            ])))

let print = function
  | Frame (stream, size) -> Printf.sprintf "frame %d %d" stream size
  | Close stream -> Printf.sprintf "close %d" stream
  | Own -> "own"
  | Take bytes -> Printf.sprintf "take %d" bytes

type run = { pushed : (string * int) list; refused : (string * int) list; batches : (int * (string * int) list * Link.Up.t list) list }

let play steps =
  let outbox = Cloud.Outbox.create () in
  let closed = Hashtbl.create 4 and waiting = Hashtbl.create 4 in
  let count key = Option.value (Hashtbl.find_opt waiting key) ~default:0 in
  let counted () = Hashtbl.fold (fun key n all -> (key, n) :: all) waiting [] in
  let push (message : Link.Up.t) run =
    let key = stream_of message in
    match Cloud.Outbox.push outbox message with
    | Queued ->
        let before = Option.fold ~none:0 ~some:count key in
        Option.iter (fun key -> Hashtbl.replace waiting key (before + 1)) key;
        { run with pushed = (label message, before) :: run.pushed }
    | Full -> { run with refused = (label message, Option.fold ~none:0 ~some:count key) :: run.refused }
  in
  let take bytes run =
    let before = counted () in
    let batch = Cloud.Outbox.take outbox ~bytes in
    List.iter (fun message -> Option.iter (fun key -> Hashtbl.replace waiting key (count key - 1)) (stream_of message)) batch;
    { run with batches = (bytes, before, batch) :: run.batches }
  in
  let run, _ =
    List.fold_left
      (fun (run, n) step ->
        match step with
        | Frame (stream, _) when Hashtbl.mem closed stream -> (run, n + 1)
        | Frame (stream, size) ->
            let data = Printf.sprintf "f%d." n ^ String.make size 'x' in
            (push (Frame { stream = id stream; data }) run, n + 1)
        | Close stream when Hashtbl.mem closed stream -> (run, n + 1)
        | Close stream ->
            Hashtbl.replace closed stream ();
            (push (Close { stream = id stream }) run, n + 1)
        | Own -> (push (Open { stream = id (100 + n); peer }) run, n + 1)
        | Take bytes -> (take bytes run, n + 1))
      ({ pushed = []; refused = []; batches = [] }, 0)
      steps
  in
  let rec drain run = match Cloud.Outbox.take outbox ~bytes:262144 with [] -> run | batch -> drain { run with batches = (262144, [], batch) :: run.batches } in
  let run = drain run in
  { pushed = List.rev run.pushed; refused = List.rev run.refused; batches = List.rev run.batches }

let tests =
  [
    Test.make ~name:"every queued message is sent once, and each stream's messages and the link's own keep their order"
      ~count:(Pbt.count 500) ~print:(Print.list print) steps (fun steps ->
        let run = play steps in
        let sent = List.concat_map (fun (_, _, batch) -> batch) run.batches in
        let order of_key messages = List.filter_map of_key messages in
        let streams = [ "own" ] @ List.init 4 (fun n -> Stream.Id.to_string (id n)) in
        let key message = Option.value (stream_of message) ~default:"own" in
        List.sort compare (List.map label sent) = List.sort compare (List.map fst run.pushed)
        && List.for_all
             (fun stream ->
               let mine message = match key message = stream with true -> Some (label message) | false -> None in
               order mine sent
               = List.filter (fun pushed -> List.exists (fun message -> label message = pushed && key message = stream) sent) (List.map fst run.pushed))
             streams);
    Test.make ~name:"a batch carries the link's own messages before any stream's" ~count:(Pbt.count 500) ~print:(Print.list print) steps
      (fun steps ->
        List.for_all
          (fun (_, _, batch) ->
            let rec owns_first = function
              | [] -> true
              | (Link.Up.Open _ | Serve _) :: rest -> owns_first rest
              | (Frame _ | Close _) :: rest -> List.for_all (fun message -> Option.is_some (stream_of message)) rest
            in
            owns_first batch)
          (play steps).batches);
    Test.make ~name:"in a batch, a stream left waiting got no fewer than one less than any other stream"
      ~count:(Pbt.count 500) ~print:(Print.list print) steps (fun steps ->
        List.for_all
          (fun (_, before, batch) ->
            let taken key = List.length (List.filter (fun message -> stream_of message = Some key) batch) in
            let most = List.fold_left (fun most (key, _) -> max most (taken key)) 0 before in
            List.for_all (fun (key, waiting) -> taken key >= waiting || taken key >= most - 1) before)
          (play steps).batches);
    Test.make ~name:"a batch's frame data stays within its bytes, but for the one frame that crossed them"
      ~count:(Pbt.count 500) ~print:(Print.list print) steps (fun steps ->
        List.for_all
          (fun (bytes, _, batch) ->
            let sizes = List.map (function Link.Up.Frame { data; _ } -> String.length data | Open _ | Serve _ | Close _ -> 64) batch in
            let before_last = List.fold_left ( + ) 0 sizes - Option.value (List.nth_opt (List.rev sizes) 0) ~default:0 in
            before_last < bytes || List.length sizes <= 1 || List.for_all (fun message -> Option.is_none (stream_of message)) batch)
          (play steps).batches);
    Test.make ~name:"a stream with its most frames waiting refuses one more, and nothing else" ~count:(Pbt.count 500) ~print:(Print.list print) steps
      (fun steps ->
        let run = play steps in
        List.for_all (fun (label, waiting) -> label.[0] = 'f' && waiting >= Cloud.Outbox.per_stream) run.refused
        && List.for_all (fun (label, waiting) -> label.[0] <> 'f' || waiting < Cloud.Outbox.per_stream) run.pushed);
  ]

let () = Pbt.run tests
