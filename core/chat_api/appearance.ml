type place = Inline | Banner | Cover of Seconds.t
type asked = Asked_inline | Asked_banner | Asked_cover of int

let asked (tree : Yojson.Safe.t) =
  match tree with
  | `List [ `String "Appear"; `Assoc fields ] -> (
      match List.assoc_opt "place" fields with Some (`String "inline") -> Some Asked_inline | Some (`String "banner") -> Some Asked_banner | Some _ | None -> None)
  | `List [ `String "Covering"; `Assoc fields ] -> (
      match List.assoc_opt "seconds" fields with Some (`Int seconds) -> Some (Asked_cover seconds) | Some _ | None -> None)
  | _ -> None

let granted places asked : Protocol.chat_place option =
  match asked with
  | Asked_inline -> List.find_map (function Inline -> Some Protocol.Appears_inline | Banner | Cover _ -> None) places
  | Asked_banner -> List.find_map (function Banner -> Some Protocol.Appears_banner | Inline | Cover _ -> None) places
  | Asked_cover seconds ->
      List.find_map
        (function Cover most -> Some (Protocol.Appears_cover { seconds = max 1 (min seconds (Seconds.to_int most)) }) | Inline | Banner -> None)
        places
