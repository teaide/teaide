type t = Buffer.t

let create () = Buffer.create 64
let uint8 t byte = Buffer.add_char t (Char.chr (byte land 0xff))

let rec varuint t number =
  if number < 0x80 then uint8 t number
  else (
    uint8 t (0x80 lor (number land 0x7f));
    varuint t (number lsr 7))

let var_bytes t bytes =
  varuint t (String.length bytes);
  Buffer.add_string t bytes

let contents t = Buffer.contents t
