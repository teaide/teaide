type t = Listening of int | Finishing of int | Closed
type event = Asked | Answered | Hung_up
type verdict = Keep | Close

let fresh = Listening 0

let step t event =
  match (t, event) with
  | Listening owed, Asked -> (Listening (owed + 1), Keep)
  | Listening owed, Answered -> (Listening (max 0 (owed - 1)), Keep)
  | Listening 0, Hung_up -> (Closed, Close)
  | Listening owed, Hung_up -> (Finishing owed, Keep)
  | Finishing 1, Answered -> (Closed, Close)
  | Finishing owed, Answered -> (Finishing (owed - 1), Keep)
  | Finishing _, (Asked | Hung_up) | Closed, (Asked | Answered | Hung_up) -> (t, Keep)
