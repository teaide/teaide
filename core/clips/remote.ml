type t = string

let granted ~hosts url =
  match String.exists (fun char -> Char.code char <= 32 || Char.code char = 127) url with
  | true -> Error (`Unreachable "a URL with a space or a control character in it")
  | false -> Result.map (fun _ -> url) (Tools.aimed ~hosts url)

let url remote = remote
let named widget remote = String.concat "/" [ "media"; widget; remote ]

let address (Protocol.Widget_id widget) remote =
  String.concat "/"
    [ "media"; widget; Signature.to_string (Signature.of_text (named widget remote)); Base64.encode_string ~alphabet:Base64.uri_safe_alphabet remote ]

let opened ~path =
  Option.to_result ~none:`Forbidden
    (Option.bind
       (Scanf.sscanf_opt path "/media/%[^/]/%[^/]/%[^/]%!" (fun widget signature encoded -> (widget, signature, encoded)))
       (fun (widget, signature, encoded) ->
         Option.bind
           (Result.to_option (Base64.decode ~alphabet:Base64.uri_safe_alphabet encoded))
           (fun remote -> Option.map (fun _ -> remote) (Signature.checked (named widget remote) ~key:signature))))
