type fresh = Opening | Asks_new | Names_none
type because = Named | Pointed | In_chat | Opened
type t = Fresh of fresh | Change of { widget : Layer.Name.t; because : because } | Unsure of Layer.Name.t
type reach = { kept : Layer.Name.t list; made : Layer.Name.t option; opened : Layer.Name.t list }

let read reach words =
  let said = Self.Names.words words in
  let one_of choices = List.find_opt (fun word -> List.mem word said) choices in
  let starting prefix = List.find_opt (String.starts_with ~prefix) said in
  let rec run needle haystack =
    match haystack with
    | [] -> None
    | _ :: rest -> (
        match List.length needle <= List.length haystack && List.filteri (fun index _ -> index < List.length needle) haystack = needle with
        | true -> Some ()
        | false -> run needle rest)
  in
  let named name =
    Option.fold
      ~none:(run (String.split_on_char ' ' (Self.Names.of_module (Layer.Name.to_string name))) said)
      ~some:(fun _ -> Some ())
      (one_of [ String.lowercase_ascii (Layer.Name.to_string name) ])
  in
  let rec article = function
    | [] -> None
    | ("a" | "an") :: rest -> Option.fold ~none:(article rest) ~some:Option.some (List.find_opt (String.starts_with ~prefix:"widget") (List.filteri (fun index _ -> index < 4) rest))
    | _ :: rest -> article rest
  in
  let widget_word = Option.fold ~none:(starting "виджет") ~some:Option.some (starting "widget") in
  let made_or_focused = Option.fold ~none:(List.nth_opt reach.opened 0) ~some:Option.some reach.made in
  let readers =
    [
      (fun () ->
        let marked = Option.map ignore (Option.bind (one_of [ "new"; "another"; "second"; "новый"; "новую"; "другой"; "второй" ]) (fun _ -> widget_word)) in
        let one_more = Option.fold ~none:(run [ "еще"; "один" ] said) ~some:Option.some (run [ "ещё"; "один" ] said) in
        Option.map (fun _ -> Fresh Asks_new) (Option.fold ~none:one_more ~some:Option.some marked));
      (fun () ->
        Option.map
          (fun _ -> Fresh Asks_new)
          (Option.fold
             ~none:(Option.bind (one_of [ "сделай"; "сделайте"; "создай"; "создайте"; "напиши"; "нарисуй"; "сделать"; "создать"; "хочу"; "нужен" ]) (fun _ -> starting "виджет"))
             ~some:Option.some (article said)));
      (fun () -> List.find_map (fun widget -> Option.map (fun _ -> Change { widget; because = Named }) (named widget)) reach.kept);
      (fun () ->
        Option.bind (one_of [ "it"; "its"; "this"; "that"; "его"; "её"; "ее"; "это"; "этот"; "эту"; "него"; "нём"; "нем" ]) (fun _ ->
            Option.map (fun widget -> Change { widget; because = Pointed }) made_or_focused));
      (fun () -> Option.map (fun widget -> Change { widget; because = In_chat }) reach.made);
      (fun () ->
        Option.map
          (fun widget ->
            Option.fold ~none:(Unsure widget)
              ~some:(fun _ -> Change { widget; because = Opened })
              (one_of
                 [
                   "add"; "change"; "make"; "remove"; "fix"; "move"; "rename"; "show"; "hide"; "use"; "put"; "set"; "replace"; "update"; "drop"; "sort";
                   "colour"; "color"; "добавь"; "измени"; "сделай"; "убери"; "исправь"; "поменяй"; "перенеси"; "покажи"; "замени"; "обнови"; "поставь";
                   "отсортируй"; "перекрась";
                 ]))
          (List.nth_opt reach.opened 0));
    ]
  in
  Option.value ~default:(Fresh Names_none) (List.find_map (fun reader -> reader ()) readers)

let line = function
  | Fresh Opening -> "A new widget, from the goal's ask"
  | Fresh Asks_new -> "A new widget: the words ask for one"
  | Fresh Names_none -> "A new widget: the words name none of your widgets, and none is open"
  | Change { widget; because = Named } -> "Changing " ^ Layer.Name.to_string widget ^ ": the words name it"
  | Change { widget; because = Pointed } -> "Changing " ^ Layer.Name.to_string widget ^ ": the words point at it"
  | Change { because = In_chat; _ } -> "Updating the widget from this chat"
  | Change { widget; because = Opened } -> "Changing " ^ Layer.Name.to_string widget ^ ": you have it open"
  | Unsure widget -> Layer.Name.to_string widget ^ " is open: the model reads whether the words change it"
