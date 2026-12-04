let of_source source =
  let uncommented line = Option.fold ~none:line ~some:(fun at -> String.sub line 0 at) (List.find_opt (fun at -> at + 1 < String.length line && String.sub line at 2 = "--") (List.init (String.length line) Fun.id)) in
  let words line = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' | '\r' -> ' ' | c -> c) line)) in
  let indented line = line = "" || line.[0] = ' ' || line.[0] = '\t' in
  let rec declared = function
    | [] -> []
    | line :: rest -> (
        match words (uncommented line) with
        | "type" :: "Msg" :: after ->
            let rec body = function next :: more when indented next -> words (uncommented next) @ body more | _ -> [] in
            after @ body rest
        | _ -> declared rest)
  in
  match declared (String.split_on_char '\n' source) with
  | "=" :: constructors ->
      List.filter_map
        (fun words -> match words with [] -> None | _ :: _ -> Some (String.concat " " words))
        (List.fold_right (fun word pieces -> match (word, pieces) with "|", _ -> [] :: pieces | _, piece :: rest -> (word :: piece) :: rest | _, [] -> [ [ word ] ]) constructors [])
  | _ -> []
