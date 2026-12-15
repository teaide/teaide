open Jsonkit.Primitives

module Id = Ident.Make (struct
  let prefix = "a_"
end)

type t = { id : Id.t; name : Name.t }

type wire = { id : string; name : string } [@@deriving to_json]

let to_json ({ id; name } : t) = (wire_to_json { id = Id.to_string id; name = Name.to_string name } :> Yojson.Safe.t)

let of_json json = Result.bind (Id.of_json "id" json) (fun id -> Result.map (fun name -> ({ id; name } : t)) (Name.of_json "name" json))
