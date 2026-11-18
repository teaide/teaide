let of_path path =
  let buffer = Buffer.create (String.length path + 8) in
  Buffer.add_string buffer "file://";
  String.iter
    (function
      | ('A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' | '/') as c -> Buffer.add_char buffer c
      | c -> Buffer.add_string buffer (Printf.sprintf "%%%02X" (Char.code c)))
    path;
  Buffer.contents buffer

let to_path uri =
  let prefix = "file://" in
  Option.map
    (fun rest ->
      let length = String.length rest in
      let buffer = Buffer.create length in
      let rec go i =
        if i < length then
          match rest.[i] with
          | '%' when i + 2 < length ->
              let decoded = int_of_string_opt ("0x" ^ String.sub rest (i + 1) 2) in
              Buffer.add_char buffer (Option.fold ~none:'%' ~some:Char.chr decoded);
              go (i + Option.fold ~none:1 ~some:(fun _ -> 3) decoded)
          | c ->
              Buffer.add_char buffer c;
              go (i + 1)
      in
      go 0;
      Buffer.contents buffer)
    (if String.starts_with ~prefix uri then Some (String.sub uri (String.length prefix) (String.length uri - String.length prefix))
     else None)
