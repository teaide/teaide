type t = { title : string option; labels : string list; figures : string list }

let read tree =
  let field name = function
    | `Assoc fields -> (
        match List.assoc_opt name fields with
        | Some (`String text) -> Some text
        | Some (`Int number) -> Some (string_of_int number)
        | Some (`Float number) -> Some (Printf.sprintf "%g" number)
        | Some _ | None -> None)
    | _ -> None
  in
  let titled found =
    Option.fold ~none:found ~some:(fun text ->
        Option.fold ~none:{ found with title = Some text } ~some:(fun _ -> { found with labels = text :: found.labels }) found.title)
  in
  let figured found parts =
    match List.filter_map Fun.id parts with
    | [] -> found
    | label :: rest -> { found with figures = String.concat " " ((label ^ match rest with [] -> "" | _ :: _ -> ":") :: rest) :: found.figures }
  in
  let rec walk found = function
    | `List (`String tag :: args) ->
        let first = Option.value ~default:`Null (List.nth_opt args 0) in
        let noted =
          match (tag, first, List.nth_opt args 1) with
          | ("Screen" | "PageHeader" | "Card"), record, _ -> titled found (field "title" record)
          | "Heading", `String text, _ -> titled found (Some text)
          | "Label", `String text, _ -> { found with labels = text :: found.labels }
          | ("Stat" | "Gauge"), record, _ -> figured found [ field "label" record; field "value" record ]
          | "BigNumber", record, _ -> figured found [ field "label" record; field "value" record; field "unit" record ]
          | "Status", _, Some (`String text) -> figured found [ Some text ]
          | ("Indicator" | "Tag"), record, _ -> figured found [ field "label" record ]
          | "Notification", record, _ -> figured found [ field "title" record ]
          | "Plot", record, _ -> figured { found with labels = Option.fold ~none:found.labels ~some:(fun title -> title :: found.labels) (field "title" record) } [ Some "chart"; field "title" record ]
          | _ -> found
        in
        List.fold_left walk noted args
    | `List items -> List.fold_left walk found items
    | `Assoc fields -> List.fold_left (fun found (_, value) -> walk found value) found fields
    | _ -> found
  in
  let found = walk { title = None; labels = []; figures = [] } tree in
  { found with labels = List.filteri (fun at _ -> at < 8) (List.rev found.labels); figures = List.filteri (fun at _ -> at < 3) (List.rev found.figures) }
