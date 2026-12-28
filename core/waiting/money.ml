(** The currencies whose amounts Stripe does not count in hundredths. *)
type odd =
  | Bhd [@name "bhd"]
  | Bif [@name "bif"]
  | Clp [@name "clp"]
  | Djf [@name "djf"]
  | Gnf [@name "gnf"]
  | Jod [@name "jod"]
  | Jpy [@name "jpy"]
  | Kmf [@name "kmf"]
  | Krw [@name "krw"]
  | Kwd [@name "kwd"]
  | Mga [@name "mga"]
  | Omr [@name "omr"]
  | Pyg [@name "pyg"]
  | Rwf [@name "rwf"]
  | Tnd [@name "tnd"]
  | Vnd [@name "vnd"]
  | Vuv [@name "vuv"]
  | Xaf [@name "xaf"]
  | Xof [@name "xof"]
  | Xpf [@name "xpf"]
[@@deriving of_json] [@@compact_variants]

type dollar = Usd [@name "usd"] [@@deriving of_json] [@@compact_variants]

let said ~currency amount =
  let currency = String.lowercase_ascii currency in
  let mark = match Derived.Word.read dollar_of_json currency with Some Usd -> "$" | None -> String.uppercase_ascii currency ^ " " in
  let parted places =
    let unit = int_of_float (10. ** float_of_int places) in
    Printf.sprintf "%d.%0*d" (amount / unit) places (amount mod unit)
  in
  mark
  ^
  match Derived.Word.read odd_of_json currency with
  | None -> parted 2
  | Some (Bhd | Jod | Kwd | Omr | Tnd) -> parted 3
  | Some (Bif | Clp | Djf | Gnf | Jpy | Kmf | Krw | Mga | Pyg | Rwf | Vnd | Vuv | Xaf | Xof | Xpf) -> string_of_int amount
