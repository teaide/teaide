module Id = Ident.Make (struct
  let prefix = "d_"
end)

type t = { id : Id.t; name : Name.t; sign : Public_key.Sign.t; box : Public_key.Box.t }

let to_json { id; name; sign; box } =
  `Assoc [ ("id", Id.to_json id); ("name", Name.to_json name); ("sign", Public_key.Sign.to_json sign); ("box", Public_key.Box.to_json box) ]

let of_json json =
  let ( let* ) = Result.bind in
  let* id = Id.of_json "id" json in
  let* name = Name.of_json "name" json in
  let* sign = Public_key.Sign.of_json "sign" json in
  let* box = Public_key.Box.of_json "box" json in
  Ok { id; name; sign; box }
