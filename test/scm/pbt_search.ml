open QCheck2

let query ?(regex = `Literal) ?(case = `Sensitive) ?(bounds = Files_search.Anywhere) pattern replacement : Files_search.asked =
  {
    pattern;
    replacement;
    regex = Some (match regex with `Regex -> Derived.Flag.On | `Literal -> Off);
    ignore_case = Some (match case with `Caseless -> Derived.Flag.On | `Sensitive -> Off);
    whole_word = Some (match bounds with Files_search.Whole_word -> Derived.Flag.On | Anywhere -> Off);
    include_ = None;
    exclude = None;
  }

let text =
  Gen.(
    map
      (fun (pieces, separator) -> String.concat "" (List.map (fun piece -> if piece = "\n" then separator else piece) pieces))
      (pair
         (list_size (int_range 0 30) (oneof_list [ "a"; "b"; "A"; "B"; " "; "\n"; "é"; "_"; "x"; "-"; "\r" ]))
         (oneof_list [ "\n"; "\r\n" ])))

let regex =
  Gen.(
    map (String.concat "")
      (list_size (int_range 1 4) (oneof_list [ "a"; "b"; "^"; "$"; "a+"; "[^a]"; "\\b"; "\\B"; "."; "(a|b)"; "b?"; "\\s"; "\\w"; "\\W" ])))

let literal = Gen.(map (String.concat "") (list_size (int_range 1 3) (oneof_list [ "a"; "b"; "é"; "ab"; " " ])))

let print_case (pattern, text) = Printf.sprintf "%S in %S" pattern text

let hits arguments text = Result.fold ~error:(fun _ -> []) ~ok:(fun query -> Files_search.hits query text) (Files_search.parse arguments)

let per_line arguments text =
  Result.fold ~error:(fun _ -> [])
    ~ok:(fun query -> List.concat (List.mapi (fun index line -> Files_search.in_line query (index + 1) line) (String.split_on_char '\n' text)))
    (Files_search.parse arguments)

let shown found = String.concat ", " (List.map (fun (hit : Files_search.hit) -> Printf.sprintf "%d:%d" hit.number (fst (Re.Group.offset hit.group 0))) found)

let project texts =
  let root = Filename.temp_dir "teaide-pbt-search" "" in
  List.iteri
    (fun index text -> Out_channel.with_open_bin (Filename.concat root (Printf.sprintf "f%d.txt" index)) (fun channel -> output_string channel text))
    texts;
  root

let call tools name (arguments : Yojson.Basic.t) =
  let tool = List.find (fun (tool : Tool.t) -> tool.name = name) tools in
  match tool.run (arguments :> Yojson.Safe.t) with Ok json -> json | Error failure -> `Assoc [ ("error", `String failure.code) ]

let () =
  let count = Pbt.count 1000 in
  Pbt.run
    [
      Test.make ~name:"a regex finds in a whole file what it finds line by line" ~count ~print:print_case (Gen.pair regex text)
        (fun (pattern, text) ->
          let arguments = query ~regex:`Regex pattern "" in
          shown (hits arguments text) = shown (per_line arguments text)
          || Test.fail_reportf "found %s, line by line %s" (shown (hits arguments text)) (shown (per_line arguments text)));
      Test.make ~name:"replacing every match replaces as many as were found, and leaves nothing to find outside whole words" ~count
        ~print:(fun ((pattern, text), (_, _, replacement)) -> print_case (pattern, text) ^ " with " ^ replacement)
        Gen.(pair (pair literal text) (triple bool bool (oneof_list [ "-"; "x"; "😀" ])))
        (fun ((pattern, text), (caseless, whole, replacement)) ->
          let arguments =
            query
              ~case:(if caseless then `Caseless else `Sensitive)
              ~bounds:(if whole then Files_search.Whole_word else Anywhere)
              pattern replacement
          in
          match Files_search.parse arguments with
          | Error _ -> true
          | Ok parsed ->
              let after, replaced = Files_search.rewritten parsed Every text in
              replaced = List.length (Files_search.hits parsed text) && (whole || Files_search.hits parsed after = []));
      Test.make ~name:"a whole-word replacement may uncover a new whole word, as in one pass of VS Code" ~count:1 Gen.unit (fun () ->
          match Files_search.parse (query ~bounds:Files_search.Whole_word " b" "-") with
          | Error _ -> false
          | Ok parsed ->
              let after, replaced = Files_search.rewritten parsed Every " b b" in
              after = "- b" && replaced = 1 && List.length (Files_search.hits parsed after) = 1);
      Test.make ~name:"keep and skip split the matches between them" ~count
        ~print:(fun ((pattern, text), chosen) -> print_case (pattern, text) ^ " " ^ String.concat "," (List.map string_of_int chosen))
        Gen.(pair (pair literal text) (list_size (int_range 0 4) (int_range 0 6)))
        (fun ((pattern, text), chosen) ->
          match Files_search.parse (query pattern "-") with
          | Error _ -> true
          | Ok parsed ->
              let total = List.length (Files_search.hits parsed text) in
              let _, kept = Files_search.rewritten parsed (Only chosen) text
              and _, skipped = Files_search.rewritten parsed (Except chosen) text in
              kept + skipped = total && kept = List.length (List.filter (fun index -> index < total) (List.sort_uniq compare chosen)));
      Test.make ~name:"pages of grep put together are the whole answer" ~count:(count / 40)
        ~print:(fun ((pattern, texts), limit) -> Printf.sprintf "%S in [%s], limit %d" pattern (String.concat "; " (List.map (Printf.sprintf "%S") texts)) limit)
        Gen.(pair (pair literal (list_size (int_range 1 6) text)) (int_range 1 4))
        (fun ((pattern, texts), limit) ->
          let root = project texts in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root))) @@ fun () ->
          let tools = Files.tools root in
          let open Yojson.Basic.Util in
          let rec pages cursor =
            let page = call tools "grep" (`Assoc [ ("pattern", `String pattern); ("limit", `Int limit); ("cursor", `Int cursor) ]) in
            to_list (member "files" page) @ match member "next" page with `Int next when next > cursor -> pages next | `Int _ -> [ `String "stuck" ] | _ -> []
          in
          let whole = to_list (member "files" (call tools "grep" (`Assoc [ ("pattern", `String pattern) ]))) in
          Yojson.Basic.equal (`List (pages 0)) (`List whole));
      Test.make ~name:"apply_replace changes what find_replace showed, and refuses a file changed since" ~count:(count / 40)
        ~print:(fun ((pattern, texts), _) -> Printf.sprintf "%S in [%s]" pattern (String.concat "; " (List.map (Printf.sprintf "%S") texts)))
        Gen.(pair (pair literal (list_size (int_range 1 4) text)) bool)
        (fun ((pattern, texts), stale) ->
          let root = project texts in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote root))) @@ fun () ->
          let tools = Files.tools root in
          let open Yojson.Basic.Util in
          let preview = call tools "find_replace" (`Assoc [ ("pattern", `String pattern); ("replacement", `String "x") ]) in
          let only =
            List.map (fun file -> `Assoc [ ("path", member "path" file); ("version", member "version" file) ]) (to_list (member "files" preview))
          in
          let touched = List.map (fun file -> to_string (member "path" file)) (to_list (member "files" preview)) in
          let before = List.map (fun path -> (path, In_channel.with_open_bin (Filename.concat root path) In_channel.input_all)) touched in
          if stale then List.iter (fun (path, text) -> Out_channel.with_open_bin (Filename.concat root path) (fun channel -> output_string channel (text ^ "!"))) before;
          let applied = call tools "apply_replace" (`Assoc [ ("pattern", `String pattern); ("replacement", `String "x"); ("only", `List only) ]) in
          match (stale, touched, member "error" applied) with
          | true, _ :: _, `String "version_conflict" ->
              List.for_all (fun (path, text) -> In_channel.with_open_bin (Filename.concat root path) In_channel.input_all = text ^ "!") before
          | true, [], _ | false, _, `Null -> member "count" applied = member "count" preview || Test.fail_reportf "%s" (Yojson.Basic.to_string applied)
          | _ -> Test.fail_reportf "%s" (Yojson.Basic.to_string applied));
    ]
