type kind = View | Widget | Layout | Layer | Pack | Session | Agent | Person | File | Diff | Comment | Integration | Setting | Command | Evidence | Machine | Terminal | Thread | Budget | Store_app
type t = { kind : kind; id : string }
type error = Not_teaide of string | Unknown_kind of string | No_id of string | Bad_escape of string

let kinds = [ View; Widget; Layout; Layer; Pack; Session; Agent; Person; File; Diff; Comment; Integration; Setting; Command; Evidence; Machine; Terminal; Thread; Budget; Store_app ]

let word = function
  | View -> "view"
  | Widget -> "widget"
  | Layout -> "layout"
  | Layer -> "layer"
  | Pack -> "pack"
  | Session -> "goal"
  | Agent -> "agent"
  | Person -> "person"
  | File -> "file"
  | Diff -> "diff"
  | Comment -> "comment"
  | Integration -> "integration"
  | Setting -> "setting"
  | Command -> "command"
  | Evidence -> "evidence"
  | Machine -> "machine"
  | Terminal -> "terminal"
  | Thread -> "thread"
  | Budget -> "budget"
  | Store_app -> "store"

let kind_of_word named = List.find_opt (fun kind -> word kind = named) kinds
let make kind id = match id with "" -> None | _ -> Some { kind; id }

let to_uri { kind; id } =
  let buffer = Buffer.create (String.length id + 24) in
  Buffer.add_string buffer ("teaide:" ^ word kind ^ "/");
  String.iter
    (fun c ->
      match (c, kind) with
      | ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' | '_' | '~'), _ | '/', (File | Layer) -> Buffer.add_char buffer c
      | _ -> Buffer.add_string buffer (Printf.sprintf "%%%02X" (Char.code c)))
    id;
  Buffer.contents buffer

let to_uri_at t ~line = to_uri t ^ "#L" ^ string_of_int line

let of_uri text =
  let text = Option.fold ~none:text ~some:(fun hash -> String.sub text 0 hash) (String.index_opt text '#') in
  let prefix = "teaide:" in
  let decoded encoded =
    let buffer = Buffer.create (String.length encoded) in
    let rec walk at =
      match (at < String.length encoded, at + 2 < String.length encoded) with
      | false, _ -> Ok (Buffer.contents buffer)
      | true, fits when encoded.[at] = '%' ->
          Option.fold ~none:(Error (`Ref (Bad_escape text)))
            ~some:(fun code ->
              Buffer.add_char buffer (Char.chr code);
              walk (at + 3))
            (match fits with
            | true -> Option.bind (int_of_string_opt ("0x" ^ String.sub encoded (at + 1) 2)) (fun code -> if code < 256 then Some code else None)
            | false -> None)
      | true, _ ->
          Buffer.add_char buffer encoded.[at];
          walk (at + 1)
    in
    walk 0
  in
  match String.starts_with ~prefix text with
  | false -> Error (`Ref (Not_teaide text))
  | true ->
      let rest = String.sub text (String.length prefix) (String.length text - String.length prefix) in
      Option.fold ~none:(Error (`Ref (No_id text)))
        ~some:(fun slash ->
          let named = String.sub rest 0 slash and encoded = String.sub rest (slash + 1) (String.length rest - slash - 1) in
          Option.fold ~none:(Error (`Ref (Unknown_kind named)))
            ~some:(fun kind -> Result.bind (decoded encoded) (fun id -> Option.to_result ~none:(`Ref (No_id text)) (make kind id)))
            (kind_of_word named))
        (String.index_opt rest '/')
