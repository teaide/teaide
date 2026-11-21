type t = string
type fingerprint = string
type refusal = Not_a_fingerprint

let mint ~random ~master =
  let rec draw () =
    let candidate =
      "tdc_" ^ String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (random 32))))
    in
    let rec holds at =
      at + String.length master <= String.length candidate
      && (String.equal (String.sub candidate at (String.length master)) master || holds (at + 1))
    in
    match String.length master with 0 -> candidate | _ when holds 0 -> draw () | _ -> candidate
  in
  draw ()

let to_string t = t
let presented text = Digestif.SHA256.(to_hex (digest_string text))
let fingerprint t = presented t
let matches stored candidate = if Eqaf.equal stored candidate then Some stored else None
let fingerprint_to_string fingerprint = fingerprint

let fingerprint_of_string text =
  if String.length text = 64 && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) text then Ok text
  else Error (`Credential Not_a_fingerprint)
