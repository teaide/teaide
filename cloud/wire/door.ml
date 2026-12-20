open Jsonkit.Primitives

module Id = struct
  type t = string

  let of_string text = Ident.hex 16 text
  let to_string t = t
end

module Key = struct
  type t = string

  let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
  let to_octets t = t
end

module Lock = struct
  type t = string

  let of_octets octets = match String.length octets with 32 -> Some octets | _ -> None
  let to_octets t = t
end

type t = { id : Id.t; lock : Lock.t; expires : float }
type visit = { host : Device.Id.t; door : Id.t; key : Key.t }
type wire = { id : string; lock : Derived.Foreign.t; expires : float } [@@deriving to_json]
type word = Door [@name "door"] [@@deriving json] [@@compact_variants]

let to_json ({ id; lock; expires } : t) = (wire_to_json { id; lock = Derived.Foreign.taken (Decode.encoded lock); expires } :> Yojson.Safe.t)

let of_json json =
  let open Result.Syntax in
  let* id = Decode.parsed "id" ~expected:"16 hex digits" Id.of_string (Decode.string "id" json) in
  let* lock = Decode.parsed "lock" ~expected:"32 octets" Lock.of_octets (Decode.octets "lock" json) in
  let* expires = Decode.number "expires" json in
  Ok ({ id; lock; expires } : t)

let live ~now (t : t) = match t.expires > now with true -> Some t | false -> None
let visit_to_string visit = String.concat "." [ Derived.Word.said word_to_json Door; Device.Id.to_string visit.host; visit.door; Decode.base64url visit.key ]

let visit_of_string text =
  let cut text = Option.map (fun at -> (String.sub text 0 at, String.sub text (at + 1) (String.length text - at - 1))) (String.index_opt text '.') in
  Option.bind (cut text) (fun (said, rest) ->
      Option.bind (Derived.Word.read word_of_json said) (fun Door ->
          Option.bind (cut rest) (fun (host, rest) ->
              Option.bind (Device.Id.of_string host) (fun host ->
                  Option.bind (cut rest) (fun (door, key) ->
                      Option.bind (Id.of_string door) (fun door ->
                          Option.map (fun key -> { host; door; key }) (Option.bind (Result.to_option (Decode.of_base64url key)) Key.of_octets)))))))
