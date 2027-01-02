type 'asker t = 'asker list
type 'asker event = Wants of 'asker | Allowed | Declined of 'asker | Left of 'asker
type 'asker verdict = Ask | Join | Let_in of 'asker list | Turn_away of 'asker | Nothing

let fresh = []

let step t event =
  match event with
  | Wants asker -> if List.mem asker t then (t, Join) else (asker :: t, Ask)
  | Allowed -> ([], Let_in t)
  | Declined asker | Left asker -> if List.mem asker t then (List.filter (fun other -> other <> asker) t, Turn_away asker) else (t, Nothing)
