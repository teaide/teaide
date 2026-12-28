let of_raw raw =
  let text = Buffer.create (String.length raw) in
  let rec decode at =
    if at < String.length raw then (
      let decoded = String.get_utf_8_uchar raw at in
      Buffer.add_utf_8_uchar text (Uchar.utf_decode_uchar decoded);
      decode (at + Uchar.utf_decode_length decoded))
  in
  decode 0;
  Buffer.contents text

module Size = struct
  type t = int

  let bytes count = count
  let kib count = count * 1024
end

let first (bytes : Size.t) text =
  if String.length text <= bytes then text
  else
    let kept = String.sub text 0 bytes in
    let ends at =
      let decoded = String.get_utf_8_uchar kept at in
      if at + Uchar.utf_decode_length decoded = bytes then Some (if Uchar.utf_decode_is_valid decoded then bytes else at) else None
    in
    String.sub kept 0 (Option.value ~default:bytes (List.find_map ends (List.filter (fun at -> at >= 0) [ bytes - 4; bytes - 3; bytes - 2; bytes - 1 ])))
