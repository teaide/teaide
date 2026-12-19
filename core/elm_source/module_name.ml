type t = string [@@deriving eq, show]
type error = Misshaped of string [@@deriving eq, show]

let of_string text =
  Option.fold ~none:(Ok text)
    ~some:(fun segment -> Error (`Module_name (Misshaped segment)))
    (List.find_opt (fun segment -> Result.is_error (Upper.of_string segment)) (String.split_on_char '.' text))

let known text = Result.fold ~ok:Fun.id ~error:(fun _ -> invalid_arg ("Elm_source.Module_name.known: " ^ text)) (of_string text)
let to_string t = t
