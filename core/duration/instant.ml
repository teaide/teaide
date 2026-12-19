type t = Ms of int [@@deriving ord]

let of_seconds seconds = Ms (Duration.to_ms (Duration.of_seconds seconds))
let now () = of_seconds (Unix.gettimeofday ())
let to_ms (Ms ms) = ms
let since (Ms earlier) (Ms later) = Duration.of_ms (later - earlier)
let before (Ms at) span = Ms (max 0 (at - Duration.to_ms span))
let of_json json = Ms (max 0 (Jsonkit.Primitives.int_of_json json))
let to_json (Ms ms) = Jsonkit.Primitives.int_to_json ms
let t_jsonschema = (Jsonkit.Primitives.int_jsonschema :> Yojson.Basic.t)
