let ec_public_key = "\x06\x07\x2a\x86\x48\xce\x3d\x02\x01"
let prime256v1 = "\x06\x08\x2a\x86\x48\xce\x3d\x03\x01\x07"

let of_pem text =
  let body =
    String.split_on_char '\n' text |> List.map String.trim |> List.filter (fun line -> line <> "" && not (String.starts_with ~prefix:"-----" line)) |> String.concat ""
  in
  let element der at =
    try
      let length, skip =
        match Char.code der.[at + 1] with
        | short when short < 0x80 -> (short, 2)
        | 0x81 -> (Char.code der.[at + 2], 3)
        | 0x82 -> ((Char.code der.[at + 2] lsl 8) lor Char.code der.[at + 3], 4)
        | _ -> raise (Invalid_argument "length")
      in
      Some (der.[at], String.sub der (at + skip) length, at + skip + length)
    with Invalid_argument _ -> None
  in
  let rec elements der at = match at >= String.length der with true -> Some [] | false -> Option.bind (element der at) (fun (tag, value, next) -> Option.map (fun rest -> (tag, value) :: rest) (elements der next)) in
  let inside expected (tag, value) = match Char.equal tag expected with true -> elements value 0 | false -> None in
  Option.bind (Result.to_option (Base64.decode body)) (fun der ->
      Option.bind (Option.bind (element der 0) (fun (tag, value, _) -> inside '\x30' (tag, value))) (function
        | [ ('\x02', "\x00"); ('\x30', algorithm); ('\x04', wrapped) ] when String.equal algorithm (ec_public_key ^ prime256v1) ->
            Option.bind (Option.bind (element wrapped 0) (fun (tag, value, _) -> inside '\x30' (tag, value))) (function
              | ('\x02', "\x01") :: ('\x04', scalar) :: _ -> Result.to_option (Mirage_crypto_ec.P256.Dsa.priv_of_octets scalar)
              | _ -> None)
        | _ -> None))

let to_pem key =
  let scalar = Mirage_crypto_ec.P256.Dsa.priv_to_octets key in
  let tlv tag value = String.make 1 tag ^ String.make 1 (Char.chr (String.length value)) ^ value in
  let inner = tlv '\x30' (tlv '\x02' "\x01" ^ tlv '\x04' scalar) in
  let der = tlv '\x30' (tlv '\x02' "\x00" ^ tlv '\x30' (ec_public_key ^ prime256v1) ^ tlv '\x04' inner) in
  let encoded = Base64.encode_string der in
  let rec lines text = match String.length text with length when length <= 64 -> [ text ] | length -> String.sub text 0 64 :: lines (String.sub text 64 (length - 64)) in
  String.concat "\n" (("-----BEGIN PRIVATE KEY-----" :: lines encoded) @ [ "-----END PRIVATE KEY-----"; "" ])
