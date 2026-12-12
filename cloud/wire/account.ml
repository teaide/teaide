module Id = Ident.Make (struct
  let prefix = "a_"
end)

type t = { id : Id.t; name : Name.t }

let to_json { id; name } = `Assoc [ ("id", Id.to_json id); ("name", Name.to_json name) ]
let of_json json = Result.bind (Id.of_json "id" json) (fun id -> Result.map (fun name -> { id; name }) (Name.of_json "name" json))
