module Id = struct
  type t = string

  let prefix = "clip-"

  let of_string text =
    match (String.length text, String.starts_with ~prefix text) with
    | length, true when length > 5 && length <= 64 && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) text -> Some text
    | _, (true | false) -> None

  let to_string id = id
  let of_protocol (Protocol.Clip_id text) = of_string text
  let to_protocol id = Protocol.Clip_id id
  let state = lazy (Random.State.make_self_init ())
  let fresh () = prefix ^ Printf.sprintf "%08x%08x" (Random.State.bits (Lazy.force state)) (Random.State.bits (Lazy.force state))
  let equal one other = String.compare one other = 0
end

module Duration = struct
  type t = int

  let of_milliseconds count = match count >= 0 with true -> Some count | false -> None
  let of_pcm bytes = max 0 bytes / 32
  let milliseconds duration = duration
end

type t = { id : Id.t; duration : Duration.t; recorded : float }

let make ~id ~duration ~recorded = { id; duration; recorded }
