(* The shared wheel (core/sessions/wheel.ml) replayed from its journal: through any sequence of taking the wheel,
   handing it over, saying words and letting them in, the queue keeps the order words were said in and never loses or
   repeats one, against a model of who holds the wheel and what waits. *)
open QCheck2

let goal = Protocol.Goal_id "g1"
let people = [| "ravi"; "maya"; "sam" |]
let steerer at = { Protocol.person = people.(at mod 3); name = String.capitalize_ascii people.(at mod 3) }

(** What a person does at the wheel. *)
type act =
  | Take of int  (** This person takes the wheel. *)
  | Hand of int * int  (** This person hands it to that one. *)
  | Say of int  (** This person says words to the running goal. *)
  | Admit of int * int  (** This person lets in the n-th waiting interjection. *)

(** The model: who holds the wheel, the ids waiting and let in, each in order. *)
type model = { holding : int option; queue : int list; entered : int list; count : int }

let print_act = function
  | Take who -> Printf.sprintf "%s takes" people.(who)
  | Hand (who, whom) -> Printf.sprintf "%s hands to %s" people.(who) people.(whom)
  | Say who -> Printf.sprintf "%s says" people.(who)
  | Admit (who, nth) -> Printf.sprintf "%s lets in #%d" people.(who) nth

let act =
  Gen.(
    oneof
      [
        map (fun who -> Take who) (int_bound 2);
        map2 (fun who whom -> Hand (who, whom)) (int_bound 2) (int_bound 2);
        map (fun who -> Say who) (int_bound 2);
        map (fun who -> Say who) (int_bound 2);
        map2 (fun who nth -> Admit (who, nth)) (int_bound 2) (int_bound 3);
      ])

let replayed acts =
  let journal bodies events = events @ List.mapi (fun at body -> { Protocol.seq = List.length events + at + 1; ts = float_of_int (List.length events + at); session = Protocol.Session_id "s"; body }) bodies in
  let asked = journal [ Protocol.Goal_asked { goal; by = people.(2); name = "Sam" } ] [] in
  List.fold_left
    (fun (events, model) act ->
      let wheel = Sessions.Wheel.of_events goal events in
      let id n = Protocol.Interjection_id (string_of_int n) in
      match act with
      | Take who -> (journal [ Sessions.Wheel.taken wheel (steerer who) ] events, { model with holding = Some who })
      | Hand (who, whom) ->
          Result.fold
            ~ok:(fun body -> (journal [ body ] events, { model with holding = Some whom }))
            ~error:(fun _ -> (events, model))
            (Sessions.Wheel.handed wheel ~by:(steerer who) (steerer whom))
      | Say who ->
          let model =
            match model.holding with
            | Some holder when holder <> who -> { model with queue = model.queue @ [ model.count ]; count = model.count + 1 }
            | Some _ | None -> { model with entered = model.entered @ [ model.count ]; count = model.count + 1 }
          in
          (journal (Sessions.Wheel.interjected wheel (id (model.count - 1)) ~by:(steerer who) ~agent:None Spoken "words") events, model)
      | Admit (who, nth) ->
          Option.fold ~none:(events, model)
            ~some:(fun (waiting : Sessions.Wheel.interjection) ->
              Result.fold
                ~ok:(fun body ->
                  let (Protocol.Interjection_id n) = waiting.id in
                  let n = int_of_string n in
                  (journal [ body ] events, { model with queue = List.filter (( <> ) n) model.queue; entered = model.entered @ [ n ] }))
                ~error:(fun _ -> (events, model))
                (Sessions.Wheel.let_in wheel ~by:(steerer who) waiting.id))
            (List.nth_opt (Sessions.Wheel.waiting wheel) nth))
    (asked, { holding = Some 2; queue = []; entered = []; count = 0 })
    acts

let numbers interjections = List.map (fun (i : Sessions.Wheel.interjection) -> let (Protocol.Interjection_id n) = i.id in int_of_string n) interjections

let () =
  Pbt.run
    [
      Test.make ~name:"the wheel's queue keeps the order words were said in, never losing or repeating one, through taking and handing over"
        ~count:(Pbt.count 300) ~print:Print.(list print_act) Gen.(list_size (int_range 0 30) act)
        (fun acts ->
          let events, model = replayed acts in
          let wheel = Sessions.Wheel.of_events goal events in
          let waiting = numbers (Sessions.Wheel.waiting wheel) and admitted = numbers (Sessions.Wheel.admitted wheel) in
          waiting = model.queue
          && admitted = model.entered
          && numbers (Sessions.Wheel.said wheel) = List.init model.count Fun.id
          && List.sort compare (waiting @ admitted) = List.init model.count Fun.id
          && Option.map (fun (holder : Protocol.steerer) -> holder.person) (Sessions.Wheel.holder wheel) = Option.map (fun at -> people.(at)) model.holding);
      Test.make ~name:"only the person at the wheel lets words in, and words let in stay let in" ~count:(Pbt.count 300) ~print:Print.(list print_act)
        Gen.(list_size (int_range 0 30) act)
        (fun acts ->
          let events, _ = replayed acts in
          let wheel = Sessions.Wheel.of_events goal events in
          let holder = Option.get (Sessions.Wheel.holder wheel) in
          let outsiders = List.filter (fun at -> people.(at) <> holder.person) [ 0; 1; 2 ] in
          List.for_all
            (fun (i : Sessions.Wheel.interjection) ->
              List.for_all (fun at -> Sessions.Wheel.let_in wheel ~by:(steerer at) i.id = Error (Not_at_wheel (Some holder))) outsiders)
            (Sessions.Wheel.waiting wheel)
          && List.for_all (fun (i : Sessions.Wheel.interjection) -> Sessions.Wheel.let_in wheel ~by:holder i.id = Error (Settled i.id)) (Sessions.Wheel.admitted wheel));
    ]
