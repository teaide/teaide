type t = ((string * int) * int) list
type standing = Within of { left : int } | Spent_out

let empty = []
let spent t ~payer ~day = Option.value ~default:0 (List.assoc_opt (payer, day) t)

let charged t ~payer ~day ~tokens ~cap =
  let total = spent t ~payer ~day + max 0 tokens in
  (((payer, day), total) :: List.remove_assoc (payer, day) t, if total >= (cap : Tokens.t :> int) then Spent_out else Within { left = (cap :> int) - total })
