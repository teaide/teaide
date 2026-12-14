type t = string
type refusal = Wrong_length of int | Not_base32 of char | Overflow

let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

let make ~time ~entropy =
  let bytes = Bytes.make 16 '\000' in
  let time = time land 0xFFFF_FFFF_FFFF in
  for at = 0 to 5 do
    Bytes.set bytes at (Char.chr ((time lsr (8 * (5 - at))) land 0xFF))
  done;
  String.iteri (fun at c -> if at < 10 then Bytes.set bytes (6 + at) c) entropy;
  let bit at = if at < 0 then 0 else (Char.code (Bytes.get bytes (at / 8)) lsr (7 - (at mod 8))) land 1 in
  String.init 26 (fun digit ->
      alphabet.[List.fold_left (fun value offset -> (value lsl 1) lor bit ((digit * 5) - 2 + offset)) 0 [ 0; 1; 2; 3; 4 ]])

let fresh ~time =
  make ~time ~entropy:(In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel 10)))

let of_string text =
  let upper = String.uppercase_ascii text in
  match String.length upper with
  | 26 -> (
      match Seq.find (fun c -> not (String.contains alphabet c)) (String.to_seq upper) with
      | Some c -> Error (`Ulid (Not_base32 c))
      | None -> if upper.[0] > '7' then Error (`Ulid Overflow) else Ok upper)
  | length -> Error (`Ulid (Wrong_length length))

let to_string t = t
let time t = String.fold_left (fun value c -> (value lsl 5) lor String.index alphabet c) 0 (String.sub t 0 10)
let compare = String.compare
let to_json t = `String t

let of_json json =
  match json with
  | `String text -> Result.fold ~ok:Fun.id ~error:(fun (`Ulid _) -> Jsonkit.of_json_error ~json "expected a ULID") (of_string text)
  | _ -> Jsonkit.of_json_error ~json "expected a ULID"

let t_jsonschema = `Assoc [ ("type", `String "string"); ("format", `String "ulid") ]
