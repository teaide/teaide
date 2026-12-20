module type S = sig
  type t

  val fresh : (int -> string) -> t
  val of_string : string -> t option
  val to_string : t -> string
  val equal : t -> t -> bool
  val to_json : t -> Yojson.Safe.t
  val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end

let hex digits text =
  match (String.length text = digits, String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) text) with
  | true, true -> Some text
  | true, false | false, (true | false) -> None

module Make (P : sig
  val prefix : string
end) =
struct
  type t = string

  let fresh random = P.prefix ^ String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (random 16))))

  let of_string text =
    let length = String.length P.prefix in
    match String.starts_with ~prefix:P.prefix text with
    | true -> Option.map (fun _ -> text) (hex 32 (String.sub text length (String.length text - length)))
    | false -> None

  let to_string t = t
  let equal left right = String.equal left right
  let to_json t = `String t
  let of_json name json = Decode.parsed name ~expected:(P.prefix ^ " and 32 hex digits") of_string (Decode.string name json)
end
