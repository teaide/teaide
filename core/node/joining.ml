open Jsonkit.Primitives

type moved = { arrived : int; whole : int option [@option] } [@@deriving json, eq]

type installing = { release : Installing.t; moved : moved option [@option] } [@@deriving json, eq]

type t =
  | Signing_in [@name "signing_in"]
  | Installing of installing [@name "installing"]
  | Starting [@name "starting"]
[@@deriving json, eq] [@@compact_variants]

let release = function Installing { release; _ } -> Some release | Signing_in | Starting -> None
