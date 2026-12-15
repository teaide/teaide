module Name = struct
  type t = string
  type refusal = Empty | Too_long | Not_text

  let of_string text =
    let text = String.trim text in
    let rec characters at count =
      if at >= String.length text then Ok count
      else
        let decoded = String.get_utf_8_uchar text at in
        match Uchar.to_int (Uchar.utf_decode_uchar decoded) with
        | _ when not (Uchar.utf_decode_is_valid decoded) -> Error (`Name Not_text)
        | code when code < 0x20 || (code >= 0x7f && code < 0xa0) -> Error (`Name Not_text)
        | _ -> characters (at + Uchar.utf_decode_length decoded) (count + 1)
    in
    Result.bind (characters 0 0) (function
      | 0 -> Error (`Name Empty)
      | count when count > 40 -> Error (`Name Too_long)
      | _ -> Ok text)

  let to_string t = t
end

type t = { id : Protocol.person_id; name : Name.t; colour : Colour.t; role : Protocol.role }

let make ~id ~name ~colour ~role = { id; name; colour; role }

module Wire = struct
  open Jsonkit.Primitives

  type t = { person : string; name : string; colour : string; role : string; item : string option [@option] [@drop_default] }
  [@@deriving to_json]
end

let presented ?item { id = Protocol.Person_id person; name; colour; role } =
  (Wire.to_json
     {
       person;
       name = Name.to_string name;
       colour = Colour.to_string colour;
       role = (match role with Protocol.Owner -> "owner" | Protocol.Guest -> "guest");
       item;
     }
    :> Yojson.Safe.t)

let to_json person = presented person
