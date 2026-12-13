type mint = unit -> Ulid.t * Stamp.t
type refusal = No_such_turn of Ulid.t

let events ~(source : Conversation.t) ~through ~author mint =
  let rec upto kept = function
    | [] -> None
    | (turn : Conversation.turn) :: rest -> if Ulid.compare turn.id through = 0 then Some (List.rev (turn :: kept)) else upto (turn :: kept) rest
  in
  Option.fold
    ~none:(Error (`Fork (No_such_turn through)))
    ~some:(fun copied ->
      let conversation = fst (mint ()) in
      let event author change =
        let id, stamp = mint () in
        ({ id; conversation; stamp; author; change } : Event.t)
      in
      let opened = event author (Forked { source = source.id; through }) in
      let titled = event author (Titled (source.title ^ " (fork)")) in
      let copies = List.map (fun (turn : Conversation.turn) -> event turn.author (Turn { turn = turn.turn; quoted = Some turn.id })) copied in
      let native =
        List.fold_left
          (fun found (turn : Conversation.turn) -> Option.fold ~none:found ~some:Option.some (List.assoc_opt turn.id source.answered_in))
          None copied
      in
      Ok (conversation, (opened :: titled :: copies) @ Option.fold ~none:[] ~some:(fun place -> [ event author (Bound (Fork_of place)) ]) native))
    (upto [] source.turns)
