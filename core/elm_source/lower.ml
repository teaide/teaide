type t = string [@@deriving eq, show]
type error = Reserved of Keyword.t | Misshaped of string [@@deriving eq, show]

let of_string text =
  match (List.find_opt (fun keyword -> String.equal (Keyword.to_string keyword) text) Keyword.all, Shape.word `Lower text) with
  | Some keyword, _ -> Error (`Lower (Reserved keyword))
  | None, Some text -> Ok text
  | None, None -> Error (`Lower (Misshaped text))

let known text = Result.fold ~ok:Fun.id ~error:(fun _ -> invalid_arg ("Elm_source.Lower.known: " ^ text)) (of_string text)
let to_string t = t
