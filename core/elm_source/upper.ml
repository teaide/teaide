type t = string [@@deriving eq, show]
type error = Misshaped of string [@@deriving eq, show]

let of_string text = Option.fold ~none:(Error (`Upper (Misshaped text))) ~some:Result.ok (Shape.word `Upper text)
let known text = Result.fold ~ok:Fun.id ~error:(fun _ -> invalid_arg ("Elm_source.Upper.known: " ^ text)) (of_string text)
let to_string t = t
