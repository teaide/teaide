module type S = sig
  type t

  val fresh : (int -> string) -> t
  val of_string : string -> t option
  val to_string : t -> string
  val equal : t -> t -> bool
  val to_json : t -> Yojson.Safe.t
  val of_json : string -> Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
end

module Make (P : sig
  val prefix : string
end) =
struct
  type t = string

  let fresh random = P.prefix ^ String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (random 16))))

  let of_string text =
    let length = String.length P.prefix in
    match String.starts_with ~prefix:P.prefix text && String.length text = length + 32 with
    | true when String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) (String.sub text length 32) -> Some text
    | true | false -> None

  let to_string t = t
  let equal left right = String.equal left right
  let to_json t = `String t
  let of_json name json = Decode.parsed name ~expected:(P.prefix ^ " and 32 hex digits") of_string (Decode.string name json)
end
