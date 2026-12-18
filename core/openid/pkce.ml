type t = string

let encoded octets = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet octets
let fresh random = encoded (random 32)
let challenge t = encoded Digestif.SHA256.(to_raw_string (digest_string t))
let verifier t = t
let answers ~challenge:expected verifier = match Eqaf.equal (challenge verifier) expected with true -> Some verifier | false -> None
