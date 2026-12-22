let domain = "teaide.dev"
let download version = "https://" ^ domain ^ "/download/" ^ version
let download_base = download "latest"
let cloud_host = "cloud." ^ domain
let cloud_origin = "https://" ^ cloud_host
let app_host = "app." ^ domain
let app_origin = "https://" ^ app_host
let cloud_port = 8790

let stamped template =
  List.fold_left
    (fun text (marker, value) -> String.concat value (Str.split_delim (Str.regexp_string marker) text))
    template
    [ ("@DOMAIN@", domain); ("@DOWNLOAD_BASE@", download_base); ("@CLOUD_ORIGIN@", cloud_origin) ]
