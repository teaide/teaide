module Item = struct
  type t =
    | Diff of Protocol.diff_id
    | Layer of Protocol.proposal_id
    | Access of Protocol.access_id
    | Pull of { pull : Protocol.pull_id; revision : string }

  let compare = Stdlib.compare

  let to_protocol : t -> Protocol.review_item = function
    | Diff diff -> Item_diff { diff }
    | Layer proposal -> Item_layer { proposal }
    | Access access -> Item_access { access }
    | Pull { pull; revision } -> Item_pull { pull; revision }

  let of_protocol : Protocol.review_item -> t = function
    | Item_diff { diff } -> Diff diff
    | Item_layer { proposal } -> Layer proposal
    | Item_access { access } -> Access access
    | Item_pull { pull; revision } -> Pull { pull; revision }
end

type verdict = Approve | Ask_changes of string
type ruling = { item : Item.t; by : Handle.t; name : string; role : Role.t; verdict : verdict; stamp : Chat.Stamp.t }

module Key = struct
  type t = Item.t * string

  let compare (a, x) (b, y) = match Item.compare a b with 0 -> String.compare x y | order -> order
end

module Latest = Map.Make (Key)

type t = ruling Latest.t

let empty = Latest.empty

let add t ruling =
  let order a b =
    match Chat.Stamp.compare a.stamp b.stamp with 0 -> Stdlib.compare (a.verdict, a.name, Role.rank a.role) (b.verdict, b.name, Role.rank b.role) | order -> order
  in
  Latest.update (ruling.item, Handle.to_string ruling.by)
    (fun known -> Some (Option.fold ~none:ruling ~some:(fun known -> if order ruling known > 0 then ruling else known) known))
    t

let of_list rulings = List.fold_left add empty rulings
let rulings t item = Latest.fold (fun (key, _) ruling found -> if Item.compare key item = 0 then ruling :: found else found) t [] |> List.rev
let equal = Latest.equal ( = )
