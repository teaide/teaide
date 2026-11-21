type t = { endpoint : string; audience : string; key : string; secret : string }

type refusal = Not_json | Not_https of string | Unknown_service of string | Bad_key | Bad_secret

(** A push service the core may POST to. *)
type service =
  | Host of string  (** Exactly this host. *)
  | Domain of string  (** Any host below this domain, never the domain itself. *)

let parse ?also json =
  let open Result.Syntax in
  let field name = function `Assoc fields -> List.assoc_opt name fields | _ -> None in
  let text name json = Option.bind (field name json) (function `String text -> Some text | _ -> None) in
  let* endpoint, p256dh, auth =
    Option.to_result ~none:(`Subscription Not_json)
      (Option.bind (text "endpoint" json) (fun endpoint ->
           Option.bind (field "keys" json) (fun keys ->
               Option.bind (text "p256dh" keys) (fun p256dh -> Option.map (fun auth -> (endpoint, p256dh, auth)) (text "auth" keys)))))
  in
  let* audience =
    let* scheme, authority =
      Option.to_result ~none:(`Subscription (Not_https endpoint))
        (Option.bind (String.index_opt endpoint ':') (fun colon ->
             let rest = String.sub endpoint (colon + 1) (String.length endpoint - colon - 1) in
             if String.starts_with ~prefix:"//" rest then
               Some
                 ( String.lowercase_ascii (String.sub endpoint 0 colon),
                   String.lowercase_ascii
                     (List.fold_left
                        (fun text stop -> List.hd (String.split_on_char stop text))
                        (String.sub rest 2 (String.length rest - 2))
                        [ '/'; '?'; '#' ]) )
             else None))
    in
    let origin = scheme ^ "://" ^ authority in
    match (also, scheme) with
    | Some allowed, _ when String.equal (String.lowercase_ascii allowed) origin -> Ok origin
    | _, "https" ->
        let host =
          match String.split_on_char ':' authority with
          | [ host ] -> host
          | [ host; port ] when port <> "" && String.for_all (fun c -> c >= '0' && c <= '9') port -> host
          | _ -> authority
        in
        Option.to_result ~none:(`Subscription (Unknown_service host))
          (List.find_map
             (function
               | Host name when String.equal name host -> Some origin
               | Domain domain
                 when String.ends_with ~suffix:("." ^ domain) host
                      && String.length host > String.length domain + 1
                      && String.for_all (fun c -> (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c = '.' || c = '-') host ->
                   Some origin
               | Host _ | Domain _ -> None)
             [
               Host "fcm.googleapis.com";
               Host "android.googleapis.com";
               Host "updates.push.services.mozilla.com";
               Domain "push.services.mozilla.com";
               Host "web.push.apple.com";
               Domain "push.apple.com";
               Domain "notify.windows.com";
             ])
    | _ -> Error (`Subscription (Not_https endpoint))
  in
  let* key =
    Option.to_result ~none:(`Subscription Bad_key)
      (Option.bind (Base64url.decode p256dh) (fun octets ->
           match (String.length octets, Mirage_crypto_ec.P256.Dsa.pub_of_octets octets) with
           | 65, Ok _ when String.starts_with ~prefix:"\004" octets -> Some octets
           | _ -> None))
  in
  let+ secret =
    Option.to_result ~none:(`Subscription Bad_secret)
      (Option.bind (Base64url.decode auth) (fun octets -> match String.length octets with 16 -> Some octets | _ -> None))
  in
  { endpoint; audience; key; secret }

let endpoint t = t.endpoint
let audience t = t.audience
let key t = t.key
let secret t = t.secret

let to_json t =
  `Assoc
    [
      ("endpoint", `String t.endpoint);
      ( "keys",
        `Assoc
          [
            ("p256dh", `String (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet t.key));
            ("auth", `String (Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet t.secret));
          ] );
    ]
