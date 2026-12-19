type block = { search : string; replace : string }
type t = block * block list
type error = Missing of string | Repeated of string

let opening = "<<<<<<< SEARCH"
let middle = "======="
let closing = ">>>>>>> REPLACE"

let parse answer =
  let rec blocks found = function
    | [] -> List.rev found
    | line :: rest when String.trim line = opening -> (
        let rec until marker taken = function
          | [] -> None
          | line :: rest when String.trim line = marker -> Some (List.rev taken, rest)
          | line :: rest -> until marker (line :: taken) rest
        in
        match until middle [] rest with
        | None -> List.rev found
        | Some (search, rest) -> (
            match until closing [] rest with
            | None -> List.rev found
            | Some (replace, rest) -> (
                match String.concat "\n" search with
                | "" -> blocks found rest
                | search -> blocks ({ search; replace = String.concat "\n" replace } :: found) rest)))
    | _ :: rest -> blocks found rest
  in
  match blocks [] (String.split_on_char '\n' answer) with [] -> None | first :: rest -> Some (first, rest)

let prose answer =
  let rec before = function
    | [] -> []
    | [ last ] when String.starts_with ~prefix:(String.trim last) opening -> []
    | line :: _ when String.trim line = opening -> []
    | line :: rest -> line :: before rest
  in
  String.concat "\n" (before (String.split_on_char '\n' answer))

let render ~search ~replace = String.concat "\n" [ opening; search; middle; replace; closing ]

let apply (first, rest) text =
  let found piece whole =
    let n = String.length piece in
    let rec from i acc = if i + n > String.length whole then List.rev acc else if String.sub whole i n = piece then from (i + 1) (i :: acc) else from (i + 1) acc in
    from 0 []
  in
  List.fold_left
    (fun text block ->
      Result.bind text (fun text ->
          match found block.search text with
          | [ at ] -> Ok (String.sub text 0 at ^ block.replace ^ String.sub text (at + String.length block.search) (String.length text - at - String.length block.search))
          | [] -> Error (`Edits (Missing block.search))
          | _ :: _ :: _ -> Error (`Edits (Repeated block.search))))
    (Ok text) (first :: rest)

let asked =
  String.concat "\n"
    [
      "To change a module you already sent, send only what changes, as blocks:";
      opening;
      "the lines to replace, copied exactly from the module, enough of them to be found once";
      middle;
      "the lines that take their place";
      closing;
      "Send the whole module instead only when most of it changes.";
    ]
