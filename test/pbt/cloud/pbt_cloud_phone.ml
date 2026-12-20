open QCheck2

let pair () =
  let phone = Cloud_seal.Keys.generate () and mac = Cloud_seal.Keys.generate () in
  let phoning, phone_hello = Cloud_seal.Channel.start () and answering, mac_hello = Cloud_seal.Channel.start () in
  (phone, mac, phoning, phone_hello, answering, mac_hello)

let kept credential = Option.get (Cloud_seal.Channel.Proof.kept (Cloud_seal.Channel.Proof.key credential))
let proof = Gen.oneof [ Gen.return Cloud_seal.Channel.Proof.asking; Gen.map kept Gen.string ]
let code = Gen.string_size ~gen:(Gen.oneof_list (List.of_seq (String.to_seq "0123456789ABCDEFGHJKMNPQRSTVWXYZ"))) (Gen.return 8)

let frames = Gen.list_size (Gen.int_range 1 12) (Gen.string_size ~gen:Gen.char (Gen.int_range 0 400))

let channels proof_up proof_down =
  let phone, mac, phoning, phone_hello, answering, mac_hello = pair () in
  ( Result.get_ok (Cloud_seal.Channel.vouched phone phoning Opener ~peer:(Cloud_seal.Keys.box_key mac) ~proof:proof_up mac_hello),
    Result.get_ok (Cloud_seal.Channel.vouched mac answering Answerer ~peer:(Cloud_seal.Keys.box_key phone) ~proof:proof_down phone_hello) )

let round_trip =
  Test.make ~name:"any frame a phone seals opens at its Mac, in order, and any the Mac seals opens at the phone" ~count:(Pbt.count 100)
    Gen.(pair proof frames)
    (fun (proof, texts) ->
      let up, down = channels proof proof in
      let carried sender receiver =
        List.fold_left
          (fun (sender, receiver, fine) text ->
            let sender, sealed = Result.get_ok (Cloud_seal.Channel.seal sender text) in
            match Cloud_seal.Channel.unseal receiver sealed with
            | Ok (receiver, plain) -> (sender, receiver, fine && String.equal plain text)
            | Error _ -> (sender, receiver, false))
          (sender, receiver, true) texts
      in
      let _, _, there = carried up down and _, _, back = carried down up in
      there && back)

let tampered =
  Test.make ~name:"a frame with any octet changed, cut short, replayed or opened under another proof is refused" ~count:(Pbt.count 200)
    Gen.(triple string (string_size ~gen:char (int_range 0 200)) (int_range 0 10_000))
    (fun (credential, text, at) ->
      let proof = kept credential and other = kept (credential ^ "\x00") in
      let up, down = channels proof proof in
      let _, sealed = Result.get_ok (Cloud_seal.Channel.seal up text) in
      let flipped =
        let bytes = Bytes.of_string sealed in
        let at = at mod Bytes.length bytes in
        Bytes.set bytes at (Char.chr (Char.code (Bytes.get bytes at) lxor 1));
        Bytes.to_string bytes
      in
      let refused frame = match Cloud_seal.Channel.unseal down frame with Error (`Seal Cloud_seal.Channel.Forged) -> true | Ok _ | Error _ -> false in
      let replayed =
        match Cloud_seal.Channel.unseal down sealed with
        | Ok (later, _) -> ( match Cloud_seal.Channel.unseal later sealed with Error (`Seal Cloud_seal.Channel.Forged) -> true | Ok _ | Error _ -> false)
        | Error _ -> false
      in
      let elsewhere =
        let up, down = channels proof other in
        let _, sealed = Result.get_ok (Cloud_seal.Channel.seal up text) in
        match Cloud_seal.Channel.unseal down sealed with Error (`Seal Cloud_seal.Channel.Forged) -> true | Ok _ | Error _ -> false
      in
      refused flipped && refused (String.sub sealed 0 (String.length sealed - 1)) && replayed && elsewhere)

let stretched =
  Test.make ~name:"a code opens its stream at the Mac only under the same code, stretched over that stream's hellos" ~count:2
    Gen.(pair code (oneof_list [ `Same; `Other ]))
    (fun (typed, shown) ->
      let shown_code = match shown with `Same -> typed | `Other -> "0" ^ String.sub typed 1 7 ^ typed in
      let up, down = channels (Cloud_seal.Channel.Proof.pairing typed) (Cloud_seal.Channel.Proof.pairing shown_code) in
      let _, sealed = Result.get_ok (Cloud_seal.Channel.seal up "{}") in
      match (Cloud_seal.Channel.unseal down sealed, shown) with
      | Ok (_, plain), `Same -> String.equal plain "{}"
      | Error (`Seal Cloud_seal.Channel.Forged), `Other -> true
      | Ok _, `Other | Error _, _ -> false)

let invited =
  Test.make ~name:"a guest's stream opens at the Mac only under the proof of the same invite's secret, and never under its door key" ~count:(Pbt.count 200)
    Gen.(triple (string_size ~gen:char (return 32)) (oneof_list [ `Same; `Other; `Door ]) (string_size ~gen:char (int_range 0 200)))
    (fun (secret, shown, text) ->
      let invite secret = Option.get (Cloud_seal.Invited.of_digest Digestif.SHA256.(to_hex (digest_string secret))) in
      let mine = invite secret in
      let held =
        match shown with
        | `Same -> Cloud_seal.Channel.Proof.invited mine
        | `Other -> Cloud_seal.Channel.Proof.invited (invite (secret ^ "\x00"))
        | `Door -> Option.get (Cloud_seal.Channel.Proof.kept (Cloud_wire.Door.Key.to_octets (Cloud_seal.Invited.key mine)))
      in
      let up, down = channels held (Cloud_seal.Channel.Proof.invited mine) in
      let _, sealed = Result.get_ok (Cloud_seal.Channel.seal up text) in
      match (Cloud_seal.Channel.unseal down sealed, shown) with
      | Ok (_, plain), `Same -> String.equal plain text
      | Error (`Seal Cloud_seal.Channel.Forged), (`Other | `Door) -> true
      | Ok _, (`Other | `Door) | Error _, (`Same | `Other | `Door) -> false)

let targets =
  Test.make ~name:"a phone's request target is taken only from a slash, printable and without a space, so it is one request line" ~count:(Pbt.count 500)
    Gen.(string_size ~gen:char (int_range 0 30))
    (fun path ->
      let line = String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) path in
      match Cloud.Phone.Target.of_string path with
      | Some _ -> String.starts_with ~prefix:"/" path && line
      | None -> not (String.starts_with ~prefix:"/" path && line))

let subprotocols =
  Test.make ~name:"a browser's /link subprotocols give its session only after ours, and only as two" ~count:(Pbt.count 300)
    Gen.(pair (list_size (int_range 0 4) (string_size ~gen:printable (int_range 0 20))) (string_size ~gen:printable (int_range 0 30)))
    (fun (words, session) ->
      let ours = Cloud_wire.Link.offered [ Cloud_wire.Link.chosen; session ] in
      let theirs = Cloud_wire.Link.offered words in
      Option.equal String.equal ours (Some session)
      && Option.equal String.equal theirs (match words with [ first; second ] when String.equal first Cloud_wire.Link.chosen -> Some second | _ -> None))

let () = Pbt.run [ round_trip; tampered; stretched; invited; targets; subprotocols ]
