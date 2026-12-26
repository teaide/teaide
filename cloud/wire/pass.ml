open Jsonkit.Primitives

type t = string
type wanted = { domain : Domain.t; door : Door.Id.t; box : Public_key.Box.t }
type held = { wanted : wanted; email : Email.t; expires : float }

let prefix = "pass."
let fits ~now wanted held =
  match held.wanted with
  | { domain; door; box }
    when held.expires > now && Domain.equal domain wanted.domain
         && String.equal (Door.Id.to_string door) (Door.Id.to_string wanted.door)
         && String.equal (Public_key.Box.to_octets box) (Public_key.Box.to_octets wanted.box) ->
      Some held
  | _ -> None

let fresh random = random 32
let secret t = t
let to_string t = prefix ^ Decode.base64url t

let of_string text =
  Option.bind
    (match String.starts_with ~prefix text with
    | true -> Result.to_option (Decode.of_base64url (String.sub text (String.length prefix) (String.length text - String.length prefix)))
    | false -> None)
    (fun secret -> match String.length secret with 32 -> Some secret | _ -> None)

type wanted_wire = { domain : string; door : string; box : Derived.Foreign.t } [@@deriving to_json]
type wire = { pass : string } [@@deriving to_json]
type held_wire = { domain : string; door : string; box : Derived.Foreign.t; email : string; expires : float } [@@deriving to_json]

let wanted_to_json ({ domain; door; box } : wanted) =
  (wanted_wire_to_json { domain = Domain.to_string domain; door = Door.Id.to_string door; box = Derived.Foreign.taken (Public_key.Box.to_json box) } :> Yojson.Safe.t)

let wanted_of_json json =
  let open Result.Syntax in
  let* domain = Domain.of_json "domain" json in
  let* door = Decode.parsed "door" ~expected:"16 hex digits" Door.Id.of_string (Decode.string "door" json) in
  let* box = Public_key.Box.of_json "box" json in
  Ok ({ domain; door; box } : wanted)

let to_json t = (wire_to_json { pass = to_string t } :> Yojson.Safe.t)
let of_json json = Decode.parsed "pass" ~expected:"a pass" of_string (Decode.string "pass" json)

let held_to_json { wanted = { domain; door; box }; email; expires } =
  (held_wire_to_json
     { domain = Domain.to_string domain; door = Door.Id.to_string door; box = Derived.Foreign.taken (Public_key.Box.to_json box); email = Email.to_string email; expires }
    :> Yojson.Safe.t)

let held_of_json json =
  let open Result.Syntax in
  let* wanted = wanted_of_json json in
  let* email = Email.of_json "email" json in
  let* expires = Decode.number "expires" json in
  Ok { wanted; email; expires }
