let decode text =
  let rec unpadded length = if length > 0 && text.[length - 1] = '=' then unpadded (length - 1) else String.sub text 0 length in
  let bare = unpadded (String.length text) in
  Option.bind
    (Result.to_option (Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet bare))
    (fun octets -> if String.equal (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets) bare then Some octets else None)
