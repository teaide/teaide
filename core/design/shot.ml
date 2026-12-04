module Id = struct
  type t = string

  let of_string text =
    match String.length text >= 1 && String.length text <= 64 && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) text with
    | true -> Some text
    | false -> None

  let to_string t = t
end

module Viewport = struct
  type t = { width : int; height : int }

  let make ~width ~height = match width >= 200 && width <= 4096 && height >= 200 && height <= 4096 with true -> Some { width; height } | false -> None

  let of_string text =
    match String.split_on_char 'x' (String.lowercase_ascii (String.trim text)) with
    | [ width; height ] -> Option.bind (int_of_string_opt width) (fun width -> Option.bind (int_of_string_opt height) (fun height -> make ~width ~height))
    | _ -> None

  let to_string t = Printf.sprintf "%dx%d" t.width t.height
end

let id ~seq (viewport : Viewport.t) = Printf.sprintf "sh%d-%s" (abs seq) (Viewport.to_string viewport)
let folder = [ ".teaide"; "design"; "shots" ]
let path ~project id = List.fold_left Filename.concat project (folder @ [ id ^ ".png" ])

type piece = Words of string | Shown of Id.t

let opening = "<teaide-shot id=\""
let marker id = opening ^ id ^ "\"/>"

let pieces text =
  let length = String.length text and size = String.length opening in
  let rec find from at =
    match at + size <= length with
    | false -> if from < length then [ Words (String.sub text from (length - from)) ] else []
    | true when String.sub text at size = opening -> (
        let closing = String.index_from_opt text (at + size) '"' in
        match Option.bind closing (fun close -> Option.map (fun id -> (close, id)) (Id.of_string (String.sub text (at + size) (close - at - size)))) with
        | Some (close, id) when close + 3 <= length && String.sub text (close + 1) 2 = "/>" ->
            let before = if at > from then [ Words (String.sub text from (at - from)) ] else [] in
            before @ (Shown id :: find (close + 3) (close + 3))
        | Some _ | None -> find from (at + 1))
    | true -> find from (at + 1)
  in
  find 0 0
