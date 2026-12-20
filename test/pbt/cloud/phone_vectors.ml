open Jsonkit.Primitives

type secrets = { sign_secret : string; box_secret : string } [@@deriving to_json]
type frame = { plain : string; sealed : string } [@@deriving to_json]

type case = {
  claim : string;
  up : frame list;  (** The phone opens the stream and seals these. *)
  down : frame list;  (** The Mac answers with these. *)
}
[@@deriving to_json]

type vectors = {
  phone_sign_secret : string;
  phone_box_secret : string;
  phone_sign : string;
  phone_box : string;
  phone_hello_secret : string;
  phone_hello : string;
  mac_box : string;
  mac_hello : string;
  typed_code : string;
  code : string;
  credential : string;
  paired_key : string;  (** The key the credential gives a paired phone's streams. *)
  invite_secret : string;  (** An invite code's secret, as its link carries it. *)
  door_key : string;  (** The key a guest shows the cloud for that invite's door. *)
  challenge : string;
  signature : string;
  cases : case list;
}
[@@deriving to_json]

let () =
  let octets label = Digestif.SHA256.(to_raw_string (digest_string label)) in
  let b64 = Base64.encode_string ~pad:false ~alphabet:Base64.uri_safe_alphabet in
  let keys label =
    Result.get_ok (Cloud_seal.Keys.of_json (secrets_to_json { sign_secret = b64 (octets (label ^ " sign")); box_secret = b64 (octets (label ^ " box")) } :> Yojson.Safe.t))
  in
  let phone = keys "phone" and mac = keys "mac" in
  let phone_box = Cloud_seal.Keys.box_key phone and mac_box = Cloud_seal.Keys.box_key mac in
  let phone_pending, phone_hello = Option.get (Cloud_seal.Channel.known (octets "phone hello")) in
  let mac_pending, mac_hello = Option.get (Cloud_seal.Channel.known (octets "mac hello")) in
  let code = "7K3M9QXZ" and credential = "tdc_" ^ String.make 64 'a' and invite_secret = String.concat "" (List.init 4 (fun _ -> "0123456789abcdef")) in
  let invite = Option.get (Cloud_seal.Invited.of_digest Digestif.SHA256.(to_hex (digest_string invite_secret))) in
  let proofs =
    [
      ("asking", Cloud_seal.Channel.Proof.asking);
      ("pairing", Cloud_seal.Channel.Proof.pairing code);
      ("paired", Option.get (Cloud_seal.Channel.Proof.kept (Cloud_seal.Channel.Proof.key credential)));
      ("invited", Cloud_seal.Channel.Proof.invited invite);
    ]
  in
  let plains = [ ""; "{\"v\":1,\"open\":\"socket\",\"path\":\"/ws\"}"; String.make 300 'x'; "\x00\xff binary" ] in
  let sealing channel =
    List.fold_left
      (fun (channel, frames) plain ->
        let channel, sealed = Result.get_ok (Cloud_seal.Channel.seal channel plain) in
        (channel, frames @ [ { plain = b64 plain; sealed = b64 sealed } ]))
      (channel, []) plains
    |> snd
  in
  let cases =
    List.map
      (fun (claim, proof) ->
        let up = Result.get_ok (Cloud_seal.Channel.vouched phone phone_pending Opener ~peer:mac_box ~proof mac_hello) in
        let down = Result.get_ok (Cloud_seal.Channel.vouched mac mac_pending Answerer ~peer:phone_box ~proof phone_hello) in
        { claim; up = sealing up; down = sealing down })
      proofs
  in
  let device = "d_" ^ String.make 32 '0' and challenge = octets "challenge" in
  let message = "teaide cloud v0 device session\n" ^ device ^ "\n" ^ challenge in
  let vectors =
    {
      phone_sign_secret = b64 (octets "phone sign");
      phone_box_secret = b64 (octets "phone box");
      phone_sign = b64 (Cloud_wire.Public_key.Sign.to_octets (Cloud_seal.Keys.sign_key phone));
      phone_box = b64 (Cloud_wire.Public_key.Box.to_octets phone_box);
      phone_hello_secret = b64 (octets "phone hello");
      phone_hello = b64 (Cloud_seal.Channel.Hello.to_octets phone_hello);
      mac_box = b64 (Cloud_wire.Public_key.Box.to_octets mac_box);
      mac_hello = b64 (Cloud_seal.Channel.Hello.to_octets mac_hello);
      typed_code = "7k3m-9qxz";
      code;
      credential;
      paired_key = b64 (Cloud_seal.Channel.Proof.key credential);
      invite_secret;
      door_key = b64 (Cloud_wire.Door.Key.to_octets (Cloud_seal.Invited.key invite));
      challenge = b64 message;
      signature = b64 (Cloud_seal.Keys.sign phone message);
      cases;
    }
  in
  print_string (Yojson.Safe.to_string (vectors_to_json vectors :> Yojson.Safe.t))
