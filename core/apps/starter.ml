type t = View | Canvas | Server | Filesystem | Game

let all = [ View; Canvas; Server; Filesystem; Game ]
let kind : t -> App.Kind.t = function View -> View | Canvas -> Canvas | Server -> Server | Filesystem -> Filesystem | Game -> Game
let to_string starter = App.Kind.to_string (kind starter)
let of_string text = List.find_opt (fun starter -> to_string starter = text) all
