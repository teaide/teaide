open Jsonkit.Primitives

type trust = Shared_secret of string | Token_endpoint of { secret : string option }
type issuer = Exactly of string list | Per_tenant of { before : string; after : string }
type expected = { trust : trust; issuer : issuer; audience : string; nonce : string; now : float }
type verified = Verified | Unverified | Unsaid

type claims = {
  issuer : string;
  subject : string;
  email : string option;
  email_verified : verified;
  name : string option;
  tenant : string option;
  object_id : string option;
  username : string option;
  hosted : string option;
  others : (string * Yojson.Safe.t) list;
}

type error = Malformed | Unsigned | Wrong_algorithm of string | Bad_signature | Wrong_issuer of string | Wrong_audience | Expired | Wrong_nonce | No_subject

module Audience = struct
  type t = Audiences of string list

  let of_json = function
    | `String audience -> Audiences [ audience ]
    | json ->
        let (Derived.Sifted.Sifted all) = Derived.Sifted.of_json string_of_json json in
        Audiences all
end

type wire = {
  iss : string option; [@option]
  aud : Audience.t option; [@option]
  azp : string option; [@option]
  exp : float option; [@option]
  nonce : string option; [@option]
  sub : string option; [@option]
  email : string option; [@option]
  email_verified : Derived.Foreign.t option; [@option]
  name : string option; [@option]
  tid : string option; [@option]
  oid : string option; [@option]
  preferred_username : string option; [@option]
  hd : string option; [@option]
}
[@@deriving of_json]


let verify expected token =
  let open Result.Syntax in
  let failed error = Error (`Id_token error) in
  let* jwt = Result.map_error (function `Jwt Jwt.Malformed -> `Id_token Malformed | `Jwt Jwt.Bad_signature -> `Id_token Bad_signature) (Jwt.decode token) in
  let* () =
    match (expected.trust, String.lowercase_ascii (Jwt.algorithm jwt)) with
    | _, ("none" | "") -> failed Unsigned
    | (Shared_secret secret | Token_endpoint { secret = Some secret }), "hs256" ->
        Result.map (fun _ -> ()) (Result.map_error (fun (`Jwt _) -> `Id_token Bad_signature) (Jwt.hs256_verified ~secret jwt))
    | Token_endpoint { secret = None }, "hs256" -> failed (Wrong_algorithm (Jwt.algorithm jwt))
    | Shared_secret _, _ -> failed (Wrong_algorithm (Jwt.algorithm jwt))
    | Token_endpoint _, _ -> Ok ()
  in
  let* wire = Result.map_error (fun (`Derived _) -> `Id_token Malformed) (Derived.read wire_of_json (Jwt.claims jwt)) in
  let issuer = Option.value ~default:"" wire.iss in
  let* () =
    match expected.issuer with
    | Exactly issuers when List.mem issuer issuers -> Ok ()
    | Per_tenant { before; after } when Option.fold ~none:false ~some:(fun tenant -> String.equal issuer (before ^ tenant ^ after)) wire.tid -> Ok ()
    | Exactly _ | Per_tenant _ -> failed (Wrong_issuer issuer)
  in
  let* () =
    match (wire.aud, wire.azp) with
    | Some (Audience.Audiences audiences), None when List.mem expected.audience audiences -> Ok ()
    | Some (Audience.Audiences audiences), Some party when List.mem expected.audience audiences && String.equal party expected.audience -> Ok ()
    | Some _, _ | None, _ -> failed Wrong_audience
  in
  let* () = match wire.exp with Some exp when exp +. 300. > expected.now -> Ok () | Some _ | None -> failed Expired in
  let* () =
    match wire.nonce with Some nonce when expected.nonce <> "" && Eqaf.equal nonce expected.nonce -> Ok () | Some _ | None -> failed Wrong_nonce
  in
  let* subject = Option.fold ~none:(failed No_subject) ~some:Result.ok (Option.bind wire.sub (fun sub -> match sub with "" -> None | sub -> Some sub)) in
  Ok
    {
      issuer;
      subject;
      email = wire.email;
      email_verified =
        Option.fold ~none:Unsaid
          ~some:(fun said -> match Derived.Foreign.given said with `Bool true | `String "true" -> Verified | `Bool false | `String "false" -> Unverified | _ -> Unsaid)
          wire.email_verified;
      name = wire.name;
      tenant = wire.tid;
      object_id = wire.oid;
      username = wire.preferred_username;
      hosted = wire.hd;
      others = List.filter (fun (key, _) -> not (List.mem key [ "iss"; "aud"; "azp"; "exp"; "nonce"; "sub"; "email"; "email_verified"; "name"; "tid"; "oid"; "preferred_username"; "hd" ])) (Option.value ~default:[] (Derived.Object.fields (Jwt.claims jwt)));
    }
