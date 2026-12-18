(** A P-256 private key in a PKCS #8 PEM file, as Apple gives out its Sign in with Apple keys ([AuthKey_<id>.p8]). *)

val of_pem : string -> Mirage_crypto_ec.P256.Dsa.priv option

val to_pem : Mirage_crypto_ec.P256.Dsa.priv -> string
