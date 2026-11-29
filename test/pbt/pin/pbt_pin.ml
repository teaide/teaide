open QCheck2

let hex = Gen.(map (fun digits -> String.init (List.length digits) (List.nth digits)) (list_size (int_range 7 40) (oneof_list (List.init 16 (fun at -> "0123456789abcdefABCDEF".[at])))))
let version = Gen.(map (String.concat ".") (list_size (int_range 1 4) (map string_of_int (int_range 0 99))))

let pin =
  Gen.oneof
    [ Gen.map (fun digits -> Printf.sprintf "commit %s" digits) hex; Gen.map (fun number -> Printf.sprintf "version %s" number) version ]

let file =
  Gen.(
    map2
      (fun before line -> String.concat "\n" (before @ [ line; "" ]))
      (list_size (int_range 0 3) (oneof_list [ ""; "# a comment"; "   "; "#commit 1234567" ]))
      pin)

let round_trip =
  Test.make ~name:"a pin file with one directive among comments and blanks parses, and prints back to that directive in lower case" ~count:(Pbt.count 2000) ~print:Fun.id file
    (fun text ->
      match Dartea_pin.of_string text with
      | Error _ -> false
      | Ok parsed ->
          let directive = List.find (fun line -> String.starts_with ~prefix:"commit " line || String.starts_with ~prefix:"version " line) (String.split_on_char '\n' text) in
          Dartea_pin.to_string parsed = String.lowercase_ascii directive && Result.is_ok (Dartea_pin.of_string (Dartea_pin.to_string parsed)))

let malformed =
  Test.make ~name:"two directives, none, or a commit that is not 7 to 40 hex digits are refused, never raised" ~count:(Pbt.count 2000) ~print:Fun.id
    Gen.(
      oneof
        [
          map2 (fun a b -> a ^ "\n" ^ b) pin pin;
          oneof_list [ ""; "# nothing\n"; "commit\n"; "commit 123456\n"; "commit 3428b35z\n"; "version 1 2\n"; "tag v1\n" ];
          map (fun digits -> "commit " ^ digits ^ "0") (map (fun digits -> digits ^ String.make 40 'a') hex);
        ])
    (fun text -> match Dartea_pin.of_string text with Error (`Pin (Dartea_pin.Malformed _)) -> true | Ok _ | Error _ -> false)

let commit_of digits = Option.get (Dartea_pin.Commit.of_string digits)

let checked =
  Test.make ~name:"a checkout passes exactly when its HEAD starts with the pinned commit and no source changed or is newer than the binary"
    ~count:(Pbt.count 3000)
    Gen.(tup4 hex hex (list_size (int_range 0 2) (oneof_list [ "lib/a.ml"; "bin/main.ml" ])) (list_size (int_range 0 2) (oneof_list [ "lib/b.ml"; "lib/dune" ])))
    (fun (pinned, other, changed, newer) ->
      let commit = commit_of pinned in
      let lowered = String.lowercase_ascii pinned in
      List.for_all
        (fun head ->
          let verdict = Dartea_pin.checked_out commit ~path:"/d/main.exe" (Some { head; changed; newer }) in
          let at = String.starts_with ~prefix:lowered (String.lowercase_ascii head) in
          match (verdict, at, changed, newer) with
          | Ok verified, true, [], [] -> Dartea_pin.Verified.path verified = "/d/main.exe"
          | Error (`Pin (Dartea_pin.Elsewhere { head = found; _ })), false, _, _ -> found = String.trim head
          | Error (`Pin (Dartea_pin.Uncommitted { files; _ })), true, _ :: _, _ -> files = changed
          | Error (`Pin (Dartea_pin.Stale { files; _ })), true, [], _ :: _ -> files = newer
          | (Ok _ | Error _), _, _, _ -> false)
        [ lowered ^ "deadbeef"; String.uppercase_ascii pinned ^ "\n"; other ])

let untracked =
  Test.make ~name:"a compiler outside a git checkout never passes a commit pin" ~count:(Pbt.count 500) hex (fun pinned ->
      match Dartea_pin.checked_out (commit_of pinned) ~path:"/usr/bin/dartea" None with Error (`Pin (Dartea_pin.Untracked _)) -> true | Ok _ | Error _ -> false)

let reported =
  Test.make ~name:"a version pin passes exactly when --version prints that version" ~count:(Pbt.count 1000) Gen.(pair version version) (fun (pinned, found) ->
      match Dartea_pin.reported pinned ~path:"/d" (found ^ "\n") with
      | Ok _ -> pinned = found
      | Error (`Pin (Dartea_pin.Other_version { found = said; _ })) -> pinned <> found && said = found
      | Error _ -> false)

let compiler =
  Test.make ~name:"DARTEA unset, empty or relative is refused; an absolute path is the compiler" ~count:(Pbt.count 500)
    Gen.(pair pin (oneof_list [ None; Some ""; Some "dartea"; Some "bin/main.exe"; Some "/opt/dartea/main.exe" ]))
    (fun (text, env) ->
      match (Dartea_pin.of_string text, env) with
      | Ok pin, (None | Some "") -> ( match Dartea_pin.compiler pin env with Error (`Pin (Dartea_pin.Unset _)) -> true | Ok _ | Error _ -> false)
      | Ok pin, Some "/opt/dartea/main.exe" -> Dartea_pin.compiler pin env = Ok "/opt/dartea/main.exe"
      | Ok pin, Some _ -> ( match Dartea_pin.compiler pin env with Error (`Pin (Dartea_pin.Missing _)) -> true | Ok _ | Error _ -> false)
      | Error _, _ -> false)

let messages =
  Test.make ~name:"every refusal names the pinned commit or version, what it found, and docs/dev.md" ~count:(Pbt.count 1000) Gen.(pair hex hex) (fun (pinned, head) ->
      let commit = commit_of pinned in
      let lowered = Dartea_pin.Commit.to_string commit in
      let contains part text =
        let rec from at = at + String.length part <= String.length text && (String.sub text at (String.length part) = part || from (at + 1)) in
        from 0
      in
      List.for_all
        (fun (error, found) -> contains lowered (Dartea_pin.message error) && contains found (Dartea_pin.message error) && contains "docs/dev.md" (Dartea_pin.message error))
        [
          (Dartea_pin.Elsewhere { pinned = commit; path = "/d/main.exe"; head }, head);
          (Dartea_pin.Untracked { pinned = commit; path = "/d/main.exe" }, "/d/main.exe");
          (Dartea_pin.Stale { pinned = commit; path = "/d/main.exe"; files = [ "lib/x.ml" ] }, "lib/x.ml");
          (Dartea_pin.Uncommitted { pinned = commit; path = "/d/main.exe"; files = [ "lib/y.ml" ] }, "lib/y.ml");
        ])

let () = Pbt.run [ round_trip; malformed; checked; untracked; reported; compiler; messages ]
