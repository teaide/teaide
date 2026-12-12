type here = Away | In of { chat : Protocol.session_ref; since : float }
type t = { spent : float; here : here }

let away = { spent = 0.; here = Away }

let spent t ~at = match t.here with Away -> t.spent | In { since; _ } -> t.spent +. Float.max 0. (at -. since)

let entered t chat ~at =
  { spent = spent t ~at; here = Option.fold ~none:Away ~some:(fun chat -> In { chat; since = at }) chat }

let chat t = match t.here with Away -> None | In { chat; _ } -> Some chat
let minutes t ~at ~minute = int_of_float (spent t ~at /. Float.max 0.001 minute)
