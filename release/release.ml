let domain = "teaide.invalid"
let download_base = "https://" ^ domain ^ "/download/latest"
let cloud_origin = "https://cloud." ^ domain

let stamped template =
  List.fold_left
    (fun text (marker, value) -> String.concat value (Str.split_delim (Str.regexp_string marker) text))
    template
    [ ("@DOMAIN@", domain); ("@DOWNLOAD_BASE@", download_base); ("@CLOUD_ORIGIN@", cloud_origin) ]
