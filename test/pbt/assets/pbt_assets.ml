open QCheck2

let outer = Filename.temp_dir "teaide-assets" ""
let root = Filename.concat outer "www"
let () =
  Unix.mkdir root 0o755;
  at_exit (fun () ->
      let rec removed path =
        if Sys.is_directory path then (
          Array.iter (fun name -> removed (Filename.concat path name)) (Sys.readdir path);
          Sys.rmdir path)
        else Sys.remove path
      in
      removed outer)

let placed name contents ~mtime =
  let file = Filename.concat root name in
  Out_channel.with_open_bin file (fun channel -> Out_channel.output_string channel contents);
  Unix.utimes file mtime mtime

let inflated body =
  let input = De.bigstring_create De.io_buffer_size and output = De.bigstring_create De.io_buffer_size in
  let plain = Buffer.create 4096 and position = ref 0 in
  let refill buffer =
    let length = min (String.length body - !position) De.io_buffer_size in
    String.iteri (fun at char -> Bigarray.Array1.set buffer at char) (String.sub body !position length);
    position := !position + length;
    length
  in
  let flush buffer length = Buffer.add_string plain (String.init length (Bigarray.Array1.get buffer)) in
  Result.map (fun _ -> Buffer.contents plain) (Gz.Higher.uncompress ~refill ~flush input output)

let contents = Gen.(oneof [ string_size (int_range 0 70_000); map (fun (word, times) -> String.concat " " (List.init times (fun _ -> word))) (pair Pbt.utf8 (int_range 0 5000)) ])
let mtime = Gen.map float_of_int (Gen.int_range 1_000_000 2_000_000_000)

let gzip = Some "gzip, deflate, br"

let header name = function
  | Assets.Found { headers; _ } | Assets.Unchanged headers -> List.assoc_opt name headers
  | Assets.Missing -> None

let tag store path ~accept_encoding = header "ETag" (Assets.answer store ~path ~accept_encoding ~if_none_match:None)

let round_trip =
  Test.make ~name:"a text file sent gzip inflates to its bytes, sent plain is its bytes, and a rebuilt file is compressed again"
    ~count:(Pbt.count 60) ~print:Print.(pair string string)
    Gen.(pair contents contents)
    (fun (first, second) ->
      let store = Assets.create ~root ~kept:(Filename.temp_dir "assets-kept" "") in
      let sent contents ~mtime =
        placed "round.js" contents ~mtime;
        ( Assets.answer store ~path:"/round.js" ~accept_encoding:gzip ~if_none_match:None,
          Assets.answer store ~path:"/round.js" ~accept_encoding:gzip ~if_none_match:None,
          Assets.answer store ~path:"/round.js" ~accept_encoding:None ~if_none_match:None )
      in
      let carries contents = function
        | ( (Assets.Found { body = packed; headers } as gzipped),
            Assets.Found { body = kept; _ },
            (Assets.Found { body = plain; _ } as identity) ) ->
            inflated packed = Ok contents
            && kept = packed
            && List.assoc_opt "Content-Encoding" headers = Some "gzip"
            && header "Vary" gzipped = Some "Accept-Encoding"
            && plain = contents
            && header "Content-Encoding" identity = None
            && header "Vary" identity = Some "Accept-Encoding"
        | _ -> false
      in
      carries first (sent first ~mtime:1_000_000.) && carries second (sent second ~mtime:1_000_001.))

let kept =
  Test.make ~name:"a new store over the same kept folder answers the gzip a first one made, and a rebuilt file is compressed anew"
    ~count:(Pbt.count 40) ~print:Print.(pair string string)
    Gen.(pair contents contents)
    (fun (first, second) ->
      let kept = Filename.temp_dir "assets-kept" "" in
      let body store = match Assets.answer store ~path:"/kept.js" ~accept_encoding:gzip ~if_none_match:None with Assets.Found { body; _ } -> Some body | Assets.Unchanged _ | Assets.Missing -> None in
      placed "kept.js" first ~mtime:1_000_000.;
      let made = body (Assets.create ~root ~kept) in
      let read = body (Assets.create ~root ~kept) in
      placed "kept.js" second ~mtime:1_000_001.;
      let rebuilt = body (Assets.create ~root ~kept) in
      made = read && Option.map inflated read = Some (Ok first) && Option.map inflated rebuilt = Some (Ok second))

let revalidated =
  Test.make ~name:"the same file keeps its tag, a new time or size changes it, a held tag gets 304 and another gets the file"
    ~count:(Pbt.count 200) ~print:Print.(quad string float float string)
    Gen.(quad (string_size (int_range 0 2000)) mtime mtime (string_size (int_range 1 3)))
    (fun (contents, first, later, more) ->
      let store = Assets.create ~root ~kept:(Filename.temp_dir "assets-kept" "") in
      placed "tag.css" contents ~mtime:first;
      let held = tag store "/tag.css" ~accept_encoding:gzip and plain = tag store "/tag.css" ~accept_encoding:None in
      let again = tag store "/tag.css" ~accept_encoding:gzip in
      let asked if_none_match = Assets.answer store ~path:"/tag.css" ~accept_encoding:gzip ~if_none_match in
      let unchanged = function Assets.Unchanged _ -> true | Assets.Found _ | Assets.Missing -> false in
      let found = function Assets.Found _ -> true | Assets.Unchanged _ | Assets.Missing -> false in
      let tagged = Option.get held in
      let revalidates =
        unchanged (asked (Some tagged))
        && unchanged (asked (Some ("\"other\", W/" ^ tagged)))
        && unchanged (asked (Some "*"))
        && found (asked (Some "\"other\""))
        && found (asked (plain))
        && header "ETag" (asked (Some tagged)) = held
      in
      placed "tag.css" contents ~mtime:(if later = first then first +. 1. else later);
      let retimed = tag store "/tag.css" ~accept_encoding:gzip in
      let retimed_found = found (asked (Some tagged)) in
      placed "tag.css" (contents ^ more) ~mtime:first;
      let resized = tag store "/tag.css" ~accept_encoding:gzip in
      held = again && held <> plain && revalidates && retimed <> held && retimed_found && resized <> held && found (asked (Some tagged)))

let packed =
  Test.make ~name:"fonts and images go as they are, with no Vary, whatever the browser accepts" ~count:(Pbt.count 50)
    ~print:Print.(pair string (option string))
    Gen.(pair (string_size (int_range 0 2000)) (option (oneof_list [ "gzip"; "*"; "gzip;q=1, br" ])))
    (fun (contents, accept_encoding) ->
      let store = Assets.create ~root ~kept:(Filename.temp_dir "assets-kept" "") in
      placed "icon.png" contents ~mtime:1_000_000.;
      match Assets.answer store ~path:"/icon.png" ~accept_encoding ~if_none_match:None with
      | Assets.Found { body; headers } -> body = contents && List.assoc_opt "Content-Encoding" headers = None && List.assoc_opt "Vary" headers = None
      | Assets.Unchanged _ | Assets.Missing -> false)

let outside =
  Test.make ~name:"a path with a . or .. part is missing even where a file is, and so is a type not served" ~count:(Pbt.count 100)
    ~print:Print.(list string)
    Gen.(list_size (int_range 0 4) (oneof_list [ ".."; "."; "" ]))
    (fun parts ->
      let store = Assets.create ~root ~kept:(Filename.temp_dir "assets-kept" "") in
      placed "round.js" "x" ~mtime:1_000_000.;
      Out_channel.with_open_bin (Filename.concat outer "round.js") (fun channel -> Out_channel.output_string channel "outside");
      placed "round.exe" "x" ~mtime:1_000_000.;
      let answered path = Assets.answer store ~path ~accept_encoding:None ~if_none_match:None in
      let path = "/" ^ String.concat "/" (parts @ [ "round.js" ]) in
      let dotted = List.exists (fun part -> part = ".." || part = ".") parts in
      answered "/round.exe" = Missing
      && (match (dotted, answered path) with
         | true, Assets.Missing -> true
         | false, Assets.Found { body = "x"; _ } -> true
         | _ -> false))

let accepted =
  let coding = Gen.oneof_list [ "gzip"; "GZip"; "x-gzip"; "*"; "br"; "deflate"; "identity" ] in
  let quality = Gen.oneof_list [ None; Some "0"; Some "0.000"; Some "0.5"; Some "1"; Some "1.0" ] in
  Test.make ~name:"Accept-Encoding allows gzip exactly when gzip, else x-gzip, else * has a non-zero quality"
    ~count:(Pbt.count 500) ~print:Print.(list (pair string (option string)))
    Gen.(list_size (int_range 0 5) (pair coding quality))
    (fun codings ->
      let header =
        String.concat ","
          (List.map (fun (name, quality) -> Option.fold ~none:(" " ^ name) ~some:(fun q -> Printf.sprintf "%s ; q=%s" name q) quality) codings)
      in
      let weight name =
        List.find_map (fun (coding, quality) -> if String.lowercase_ascii coding = name then Some (Option.fold ~none:1. ~some:float_of_string quality) else None) codings
      in
      let expected =
        Option.fold ~none:Assets.Encoding.Identity
          ~some:(fun quality -> if quality > 0. then Assets.Encoding.Gzip else Identity)
          (List.find_map weight [ "gzip"; "x-gzip"; "*" ])
      in
      Assets.Encoding.accepted (Some header) = expected && Assets.Encoding.accepted None = Identity)

let () = Pbt.run [ round_trip; kept; revalidated; packed; outside; accepted ]
