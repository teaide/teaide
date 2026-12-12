let generator =
  let shared = lazy (Mirage_crypto_rng.create (module Mirage_crypto_rng_unix.Getentropy)) in
  fun () -> Lazy.force shared

let octets count = Mirage_crypto_rng.generate ~g:(generator ()) count
