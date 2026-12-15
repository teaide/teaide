type t = { path : string; title : string; origin : Event.origin option; body : string }

let of_markdown ~path text =
  let lines = String.split_on_char '\n' (String.concat "" (String.split_on_char '\r' text)) in
  let fields, body =
    match lines with
    | first :: rest when String.trim first = "---" -> (
        let rec split kept = function
          | line :: after when String.trim line = "---" -> Some (List.rev kept, after)
          | line :: after -> split (line :: kept) after
          | [] -> None
        in
        match split [] rest with
        | Some (front, after) ->
            ( List.filter_map
                (fun line -> Option.map (fun colon -> (String.trim (String.sub line 0 colon), String.trim (String.sub line (colon + 1) (String.length line - colon - 1)))) (String.index_opt line ':'))
                front,
              after )
        | None -> ([], lines))
    | _ -> ([], lines)
  in
  let body = String.concat "\n" body in
  let heading =
    List.find_map
      (fun line -> if String.starts_with ~prefix:"# " line then Some (String.trim (String.sub line 2 (String.length line - 2))) else None)
      (String.split_on_char '\n' body)
  in
  let named = Filename.remove_extension (Filename.basename path) in
  {
    path;
    title = Option.value ~default:(Option.value ~default:named heading) (List.find_map (function "title", value -> Some value | _ -> None) fields);
    origin =
      Option.map
        (fun key -> { Event.source = Notion; key; url = Option.value ~default:("https://www.notion.so/" ^ key) (List.find_map (function "notion_url", value -> Some value | _ -> None) fields) })
        (List.find_map (function "notion", value -> Some value | _ -> None) fields);
    body;
  }

let front ~title ~(origin : Event.origin) =
  String.concat "\n" [ "---"; "title: " ^ title; Event.source_to_string origin.source ^ ": " ^ origin.key; Event.source_to_string origin.source ^ "_url: " ^ origin.url; "---"; "" ]
