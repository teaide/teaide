open Jsonkit.Primitives

type carried = Fetched_there [@name "fetched_there"] | Fetched_here [@name "fetched_here"] [@@deriving json, eq] [@@compact_variants]
type t = { version : string; platform : string; carried : carried } [@@deriving json, eq]

let said ~host t =
  Printf.sprintf "Installing TeaIDE %s for %s on %s: %s…" t.version t.platform host
    (match t.carried with Fetched_there -> "the host downloads it" | Fetched_here -> "the host cannot download it, so it is downloaded here and copied over ssh")
