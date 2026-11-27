type source = Carbon | Design_md
type t = { spacing : float list; type_sizes : float list; inset : float; source : source }
type off = { value : float; nearest : float }

let carbon =
  {
    spacing = [ 1.; 2.; 3.; 4.; 8.; 12.; 16.; 24.; 32.; 40.; 48.; 64.; 80.; 96.; 160. ];
    type_sizes = [ 12.; 14.; 16.; 18.; 20.; 24.; 28.; 32.; 36.; 42.; 48.; 54.; 60.; 68.; 76.; 84.; 92. ];
    inset = 16.;
    source = Carbon;
  }

let of_design_md text =
  let lines = List.map String.trim (String.split_on_char '\n' text) in
  let rec block inside = function
    | [] -> []
    | line :: rest when (not inside) && (line = "```tokens" || line = "~~~tokens") -> block true rest
    | line :: rest when inside && (String.starts_with ~prefix:"```" line || String.starts_with ~prefix:"~~~" line) -> block false rest
    | line :: rest when inside -> line :: block true rest
    | _ :: rest -> block false rest
  in
  let found = block false lines in
  let values key =
    List.find_map
      (fun line ->
        match String.index_opt line ':' with
        | Some colon when String.trim (String.sub line 0 colon) = key -> (
            match
              List.filter_map
                (fun word -> float_of_string_opt (if String.ends_with ~suffix:"px" word then String.sub word 0 (String.length word - 2) else word))
                (String.split_on_char ' ' (String.map (function ',' -> ' ' | c -> c) (String.sub line (colon + 1) (String.length line - colon - 1))))
            with
            | [] -> None
            | numbers -> Some (List.sort_uniq Float.compare (List.filter (fun number -> number > 0.) numbers)))
        | Some _ | None -> None)
      found
  in
  match (values "spacing", values "type", values "inset") with
  | None, None, None -> carbon
  | spacing, type_sizes, inset ->
      {
        spacing = Option.fold ~none:carbon.spacing ~some:(fun steps -> List.sort_uniq Float.compare (1. :: 2. :: 3. :: steps)) spacing;
        type_sizes = Option.value ~default:carbon.type_sizes type_sizes;
        inset = Option.fold ~none:carbon.inset ~some:(List.fold_left Float.max 0.) inset;
        source = Design_md;
      }

let tokens ~spacing ~type_sizes ~inset =
  let written numbers = String.concat " " (List.map (fun number -> Printf.sprintf "%g" number) numbers) in
  String.concat "\n" [ "```tokens"; "spacing: " ^ written spacing; "type: " ^ written type_sizes; "inset: " ^ written [ inset ]; "```"; "" ]

let off steps value =
  Option.bind
    (List.fold_left
       (fun best step -> match best with Some kept when Float.abs (kept -. value) <= Float.abs (step -. value) -> best | _ -> Some step)
       None steps)
    (fun nearest -> match Float.abs (nearest -. value) <= 0.5 with true -> None | false -> Some { value; nearest })
