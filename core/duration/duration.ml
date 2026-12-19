type t = Ms of int [@@deriving ord]

let in_a_second = 1000

let of_ms ms = Ms (max 0 ms)
let zero = Ms 0
let of_seconds seconds = of_ms (Float.to_int (Float.round (seconds *. float_of_int in_a_second)))
let to_ms (Ms ms) = ms
let to_seconds (Ms ms) = float_of_int ms /. float_of_int in_a_second
let add (Ms a) (Ms b) = Ms (a + b)
let now () = of_seconds (Unix.gettimeofday ())
let between earlier later = of_seconds (later -. earlier)
let sleep span = Lwt_unix.sleep (to_seconds span)
let timeout span ~late work = Lwt.pick [ work; Lwt.map (fun () -> late) (sleep span) ]

let said (Ms ms) =
  match (ms mod in_a_second, ms / in_a_second) with
  | 0, seconds when seconds >= 60 && seconds mod 60 = 0 -> string_of_int (seconds / 60) ^ " min"
  | 0, seconds -> string_of_int seconds ^ " s"
  | _, _ -> string_of_int ms ^ " ms"

let of_json json = of_ms (Jsonkit.Primitives.int_of_json json)
let to_json span = Jsonkit.Primitives.int_to_json (to_ms span)
let t_jsonschema = (Jsonkit.Primitives.int_jsonschema :> Yojson.Basic.t)
