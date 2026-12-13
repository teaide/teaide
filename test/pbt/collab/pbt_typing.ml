open QCheck2

let person n =
  Collab.Person.make ~id:(Protocol.Person_id (Printf.sprintf "p%d" n))
    ~name:(Result.get_ok (Collab.Person.Name.of_string (Printf.sprintf "Person %d" n)))
    ~colour:(Collab.Colour.nth n) ~role:(if n = 0 then Protocol.Owner else Protocol.Guest)

let heard = Gen.(list_size (int_range 0 20) (triple (int_range 0 3) (float_range 0. 2.) (option (oneof_list [ "goal:g1"; "thread:t1" ]))))

let played steps =
  List.fold_left
    (fun (typing, at, last) (who, wait, said) ->
      let at = at +. wait in
      (Collab.Typing.heard typing (person who) ~at said, at, (who, (at, said)) :: List.remove_assoc who last))
    (Collab.Typing.empty, 0., []) steps

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"typing: someone shows as typing, once, exactly while their last word named a chat and came less than the window ago" ~count
        Gen.(pair heard (float_range 0. 10.))
        (fun (steps, later) ->
          let typing, at, last = played steps in
          let now = at +. later in
          let shown = Collab.Typing.current typing ~at:now in
          List.for_all
            (fun (who, (since, said)) ->
              let expected = match said with Some item when now < since +. Collab.Typing.window -> Some item | _ -> None in
              List.find_map (fun ((someone : Collab.Person.t), item) -> if someone.id = (person who).id then Some item else None) shown = expected)
            last
          && List.length shown = List.length (List.sort_uniq compare (List.map (fun ((someone : Collab.Person.t), _) -> someone.id) shown)));
      Test.make ~name:"typing: nobody is typing once the window has passed since the last word, and nothing is left to lapse" ~count heard
        (fun steps ->
          let typing, at, _ = played steps in
          let after = at +. Collab.Typing.window in
          Collab.Typing.current typing ~at:after = [] && Collab.Typing.lapses typing ~at:after = None);
    ]
