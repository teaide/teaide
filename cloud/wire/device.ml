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

let wire ({ id; name; sign; box; kind } : t) =
  {
       id = Id.to_string id; name = Name.to_string name;
       sign = Derived.Foreign.taken (Public_key.Sign.to_json sign);
       box = Derived.Foreign.taken (Public_key.Box.to_json box);
       kind = Option.map Kind.to_string kind;
  }

let to_json device = (wire_to_json (wire device) :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let* id = Id.of_json "id" json in
  let* name = Name.of_json "name" json in
  let* sign = Public_key.Sign.of_json "sign" json in
  let* box = Public_key.Box.of_json "box" json in
  let* kind = Kind.of_json "kind" json in
  Ok ({ id; name; sign; box; kind } : t)

type listing = { devices : wire list } [@@deriving to_json]
type revoked = { revoked : string } [@@deriving to_json]

let list_to_json devices = (listing_to_json { devices = List.map wire devices } :> Yojson.Safe.t)
let list_of_json json = Decode.list "devices" of_json json
let revoked_of_json json = Id.of_json "revoked" json
let revoked_to_json id = (revoked_to_json { revoked = Id.to_string id } :> Yojson.Safe.t)
