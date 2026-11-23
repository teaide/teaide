type error = No_pages
type page = { id : string; title : string; path : string; markdown : string }

let id_of text =
  let hex c = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F') in
  let length = String.length text in
  let bounded at width = (at = 0 || not (hex text.[at - 1])) && (at + width = length || not (hex text.[at + width])) in
  let plain at = at + 32 <= length && bounded at 32 && String.for_all hex (String.sub text at 32) in
  let dashed at =
    at + 36 <= length && bounded at 36
    && List.for_all (fun dash -> text.[at + dash] = '-') [ 8; 13; 18; 23 ]
    && String.for_all (fun c -> hex c || c = '-') (String.sub text at 36)
  in
  List.fold_left
    (fun found at ->
      if plain at then Some (String.lowercase_ascii (String.sub text at 32))
      else if dashed at then Some (String.lowercase_ascii (String.concat "" (String.split_on_char '-' (String.sub text at 36))))
      else found)
    None
    (List.init length (fun at -> at))

let import files =
  let decoded text =
    let buffer = Buffer.create (String.length text) in
    let rec walk at =
      if at >= String.length text then ()
      else if text.[at] = '%' && at + 2 < String.length text then (
        match int_of_string_opt ("0x" ^ String.sub text (at + 1) 2) with
        | Some code ->
            Buffer.add_char buffer (Char.chr code);
            walk (at + 3)
        | None ->
            Buffer.add_char buffer '%';
            walk (at + 1))
      else (
        Buffer.add_char buffer text.[at];
        walk (at + 1))
    in
    walk 0;
    Buffer.contents buffer
  in
  let found =
    List.filter_map
      (fun (path, contents) ->
        let name = Filename.remove_extension (Filename.basename path) in
        if Filename.extension path <> ".md" then None
        else
          Option.map
            (fun id ->
              let title =
                match String.rindex_opt name ' ' with
                | Some space when id_of (String.sub name (space + 1) (String.length name - space - 1)) = Some id -> String.trim (String.sub name 0 space)
                | Some _ | None -> name
              in
              (id, (if title = "" then "Untitled" else title), contents))
            (id_of name))
      files
  in
  let found = List.sort_uniq (fun (one, _, _) (other, _, _) -> String.compare one other) found in
  match found with
  | [] -> Error (`Notion No_pages)
  | _ ->
      let slug title =
        let buffer = Buffer.create (String.length title) in
        String.iter
          (fun c ->
            match c with
            | 'a' .. 'z' | '0' .. '9' -> Buffer.add_char buffer c
            | 'A' .. 'Z' -> Buffer.add_char buffer (Char.lowercase_ascii c)
            | c when Char.code c >= 0x80 -> Buffer.add_char buffer c
            | _ -> if Buffer.length buffer > 0 && Buffer.nth buffer (Buffer.length buffer - 1) <> '-' then Buffer.add_char buffer '-')
          title;
        let text = Buffer.contents buffer in
        let text = if String.ends_with ~suffix:"-" text then String.sub text 0 (String.length text - 1) else text in
        if text = "" then "page" else text
      in
      let paths =
        List.fold_left
          (fun taken (id, title, _) ->
            let wanted = slug title ^ ".md" in
            let path = if List.exists (fun (_, path) -> path = wanted) taken then slug title ^ "-" ^ String.sub id 0 6 ^ ".md" else wanted in
            taken @ [ (id, path) ])
          [] found
      in
      let rewritten text =
        let length = String.length text in
        let buffer = Buffer.create length in
        let rec walk at =
          if at >= length then ()
          else if at + 1 < length && text.[at] = ']' && text.[at + 1] = '(' then
            match String.index_from_opt text (at + 2) ')' with
            | Some close ->
                let target = String.sub text (at + 2) (close - at - 2) in
                let known =
                  if String.ends_with ~suffix:".md" (decoded target) || String.starts_with ~prefix:"https://www.notion.so/" target || String.starts_with ~prefix:"https://notion.so/" target then
                    Option.bind (id_of (decoded target)) (fun id -> List.assoc_opt id paths)
                  else None
                in
                Buffer.add_string buffer "](";
                Buffer.add_string buffer (Option.value ~default:target known);
                Buffer.add_char buffer ')';
                walk (close + 1)
            | None ->
                Buffer.add_char buffer text.[at];
                walk (at + 1)
          else (
            Buffer.add_char buffer text.[at];
            walk (at + 1))
        in
        walk 0;
        Buffer.contents buffer
      in
      Ok
        (List.map
           (fun (id, title, contents) ->
             let path = List.assoc id paths in
             { id; title; path; markdown = Doc.front ~title ~origin:{ source = Notion; key = id; url = "https://www.notion.so/" ^ id } ^ rewritten contents })
           found)
