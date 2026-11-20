type t = { text : string; shapes : string list list }
type error = Empty | Unclosed of string

let segments path = List.filter (fun segment -> segment <> "" && segment <> ".") (String.split_on_char '/' path)

let parse written =
  let text = String.trim written in
  let rec expanded pattern =
    match String.index_opt pattern '{' with
    | None -> Ok [ pattern ]
    | Some opening ->
        Option.fold
          ~none:(Error (`Glob (Unclosed text)))
          ~some:(fun closing ->
            let before = String.sub pattern 0 opening
            and inside = String.sub pattern (opening + 1) (closing - opening - 1)
            and after = String.sub pattern (closing + 1) (String.length pattern - closing - 1) in
            List.fold_right
              (fun part rest -> Result.bind (expanded (before ^ part ^ after)) (fun found -> Result.map (List.append found) rest))
              (String.split_on_char ',' inside) (Ok []))
          (String.index_from_opt pattern opening '}')
  in
  match segments text with
  | [] -> Error (`Glob Empty)
  | _ :: _ ->
      Result.map
        (fun patterns ->
          {
            text;
            shapes =
              List.map
                (fun pattern -> match String.contains pattern '/' with true -> segments pattern | false -> "**" :: segments pattern)
                patterns;
          })
        (expanded text)

let text t = t.text

let test t path =
  let rec within pattern name i j =
    match (i = String.length pattern, j = String.length name) with
    | true, ended -> ended
    | false, _ -> (
        match pattern.[i] with
        | '*' -> within pattern name (i + 1) j || (j < String.length name && within pattern name i (j + 1))
        | '?' -> j < String.length name && within pattern name (i + 1) (j + 1)
        | c -> j < String.length name && name.[j] = c && within pattern name (i + 1) (j + 1))
  in
  let rec spans shape parts =
    match (shape, parts) with
    | [], [] -> true
    | "**" :: rest, _ -> spans rest parts || (match parts with _ :: more -> spans shape more | [] -> false)
    | _ :: _, [] | [], _ :: _ -> false
    | segment :: rest, part :: more -> within segment part 0 0 && spans rest more
  in
  match List.exists (fun shape -> spans shape (segments path)) t.shapes with true -> `Match | false -> `Miss
