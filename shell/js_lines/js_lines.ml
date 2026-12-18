type counts = (string * int) list
type change = Rose of { file : string; was : int; now : int } | Fell of { file : string; was : int; now : int }

let counted sources =
  List.sort compare
    (List.filter_map
       (fun (file, text) ->
         match List.length (List.filter (fun line -> String.trim line <> "") (String.split_on_char '\n' text)) with
         | 0 -> None
         | lines -> Some (file, lines))
       sources)

let baseline text =
  List.fold_left
    (fun read line ->
      Result.bind read (fun counts ->
          match String.split_on_char ' ' (String.trim line) with
          | [ "" ] -> Ok counts
          | [ file; lines ] ->
              Option.to_result ~none:(`Js_lines ("not a count: " ^ line)) (Option.map (fun lines -> (file, lines) :: counts) (int_of_string_opt lines))
          | _ -> Error (`Js_lines ("not a baseline line: " ^ line))))
    (Ok []) (String.split_on_char '\n' text)
  |> Result.map (List.sort compare)

let changes ~baseline counts =
  let files = List.sort_uniq compare (List.map fst baseline @ List.map fst counts) in
  List.filter_map
    (fun file ->
      let was = Option.value ~default:0 (List.assoc_opt file baseline) and now = Option.value ~default:0 (List.assoc_opt file counts) in
      match compare now was with
      | 0 -> None
      | rising when rising > 0 -> Some (Rose { file; was; now })
      | _ -> Some (Fell { file; was; now }))
    files

let total counts = List.fold_left (fun sum (_, lines) -> sum + lines) 0 counts
let to_baseline counts = String.concat "" (List.map (fun (file, lines) -> Printf.sprintf "%s %d\n" file lines) counts)
