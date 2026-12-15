open Jsonkit.Primitives

type place = Inline | Banner | Cover of Seconds.t
type asked = Asked_inline | Asked_banner | Asked_cover of int | Waits_in_bar | Asks_from_bar

type location = In_line [@name "inline"] | In_banner [@name "banner"] [@@deriving of_json] [@@compact_variants]

type request =
  | Appear of { place : location }
  | Covering of { seconds : int }
  | WaitsInBar of Derived.Foreign.t Derived.Keyed.t
  | AsksFromBar of Derived.Foreign.t Derived.Keyed.t
[@@deriving of_json] [@@compact_variants]

let asked tree =
  Result.to_option (Derived.read request_of_json tree)
  |> Option.map (function
         | Appear { place = In_line } -> Asked_inline
         | Appear { place = In_banner } -> Asked_banner
         | Covering { seconds } -> Asked_cover seconds
         | WaitsInBar _ -> Waits_in_bar
         | AsksFromBar _ -> Asks_from_bar)

let granted places (bar : Bar.t) asked : Protocol.chat_place option =
  match asked with
  | Waits_in_bar | Asks_from_bar -> (
      match (bar, asked) with
      | No_bar, _ -> None
      | Bar { reach = Above_apps; _ }, Asks_from_bar -> Some Appears_above
      | Bar _, _ -> Some Appears_in_bar)
  | Asked_inline -> List.find_map (function Inline -> Some Protocol.Appears_inline | Banner | Cover _ -> None) places
  | Asked_banner -> List.find_map (function Banner -> Some Protocol.Appears_banner | Inline | Cover _ -> None) places
  | Asked_cover seconds ->
      List.find_map
        (function Cover most -> Some (Protocol.Appears_cover { seconds = max 1 (min seconds (Seconds.to_int most)) }) | Inline | Banner -> None)
        places
