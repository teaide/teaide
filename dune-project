(lang dune 3.20)

(using melange 0.1)

(name teaide)

(generate_opam_files true)

(license FSL-1.1-ALv2)

(package
 (name teaide)
 (synopsis "An IDE where people review and agents write")
 (depends
  (ocaml
   (>= 5.4.0))
  dune
  lwt
  yojson
  re
  digestif
  base64
  eqaf
  decompress
  mirage-crypto
  mirage-crypto-ec
  mirage-crypto-rng
  qrc
  melange
  dream
  ipaddr
  sqlite3
  sqlgg
  kdf
  jsonkit
  trace
  mtime
  ocurl
  opentelemetry
  opentelemetry-client
  opentelemetry-client-ocurl
  ambient-context-lwt
  (qcheck-core :with-test)))
