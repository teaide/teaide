open Jsonkit.Primitives

module Id = Ident.Make (struct
  let prefix = "d_"
end)

type t = { id : Id.t; name : Name.t; sign : Public_key.Sign.t; box : Public_key.Box.t; kind : Kind.t option }

type wire = {
  id : string; name : string;
  sign : Derived.Foreign.t;
  box : Derived.Foreign.t;
  kind : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let to_json ({ id; name; sign; box; kind } : t) =
  (wire_to_json
     {
       id = Id.to_string id; name = Name.to_string name;
       sign = Derived.Foreign.taken (Public_key.Sign.to_json sign);
       box = Derived.Foreign.taken (Public_key.Box.to_json box);
       kind = Option.map Kind.to_string kind;
     }
    :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let* id = Id.of_json "id" json in
  let* name = Name.of_json "name" json in
  let* sign = Public_key.Sign.of_json "sign" json in
  let* box = Public_key.Box.of_json "box" json in
  let* kind = Kind.of_json "kind" json in
  Ok ({ id; name; sign; box; kind } : t)
