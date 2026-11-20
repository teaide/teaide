open QCheck2

let name = Gen.(map (String.concat "") (list_size (int_range 1 6) (oneof_list [ "A"; "B"; "_"; "OPAM"; "PATH"; "x"; "9" ])))

let environment_round_trip =
  Test.make ~name:"opam env --sexp is read back as the variables it prints" ~count:(Pbt.count 500)
    ~print:(fun pairs -> String.concat "; " (List.map (fun (key, value) -> Printf.sprintf "%s=%S" key value) pairs))
    Gen.(list_size (int_range 0 8) (pair name Pbt.utf8))
    (fun pairs ->
      let printed = "(\n" ^ String.concat "" (List.map (fun (key, value) -> Printf.sprintf "  (%S %S)\n" key value) pairs) ^ ")\n" in
      match Toolchain.environment_of_sexp printed with
      | Ok read -> read = pairs
      | Error (`Toolchain error) -> Test.fail_reportf "%s on %S" (Yojson.Safe.to_string (Toolchain.json_of_error error)) printed)

let environment_rejects =
  Test.make ~name:"a truncated opam env --sexp is refused, never half read" ~count:(Pbt.count 300)
    ~print:(fun (pairs, cut) -> Printf.sprintf "%d pairs cut at %d" (List.length pairs) cut)
    Gen.(pair (list_size (int_range 1 6) (pair name Pbt.utf8)) nat_small)
    (fun (pairs, cut) ->
      let printed = "(" ^ String.concat "" (List.map (fun (key, value) -> Printf.sprintf "(%S %S)" key value) pairs) ^ ")" in
      let cut = cut mod String.length printed in
      match Toolchain.environment_of_sexp (String.sub printed 0 cut) with Ok _ -> false | Error (`Toolchain _) -> true)

let problem =
  Gen.(
    let path = map (fun parts -> String.concat "/" parts ^ ".ml") (list_size (int_range 1 3) (oneof_list [ "src"; "example"; "a-b"; "router"; "x_y" ])) in
    let words = map (String.concat " ") (list_size (int_range 1 6) (oneof_list [ "This"; "expression"; "has"; "type"; "int"; "'a"; "Lwt.t"; "->"; "unused"; "value"; "x." ])) in
    let severity =
      oneof
        [
          pure (Ocaml_output.Error, None);
          map (fun number -> (Ocaml_output.Error, Some (string_of_int number))) (int_range 1 70);
          map (fun number -> (Ocaml_output.Warning, Some (string_of_int number))) (int_range 1 70);
          map (fun alert -> (Ocaml_output.Alert, Some alert)) (oneof_list [ "deprecated"; "unstable" ]);
        ]
    in
    map
      (fun ((path, line, span, start), (width, (severity, code), (first, more))) ->
        {
          Ocaml_output.path;
          line;
          column = start + 1;
          end_line = line + span;
          end_column = (if span = 0 then start + width + 1 else width + 1);
          severity;
          code;
          message = String.concat "\n" (first :: more);
        })
      (pair (quad path (int_range 1 900) (int_range 0 3) (int_range 0 60)) (triple (int_range 1 40) severity (pair words (list_size (int_range 0 2) words)))))

let rendered (problem : Ocaml_output.problem) =
  let lines =
    if problem.end_line = problem.line then Printf.sprintf "line %d" problem.line else Printf.sprintf "lines %d-%d" problem.line problem.end_line
  in
  let kind =
    match (problem.severity, problem.code) with
    | Error, None -> "Error"
    | Error, Some code -> Printf.sprintf "Error (warning %s [some-name])" code
    | Warning, Some code -> Printf.sprintf "Warning %s [some-name]" code
    | Warning, None -> "Warning"
    | Alert, Some name -> "Alert " ^ name
    | Alert, None -> "Alert"
  in
  let message = match String.split_on_char '\n' problem.message with first :: more -> String.concat "\n" (first :: List.map (fun line -> "  " ^ line) more) | [] -> "" in
  Printf.sprintf "File %S, %s, characters %d-%d:\n%d | let x = y\n        ^^^^^\n%s: %s\n" problem.path lines (problem.column - 1)
    (problem.end_column - 1) problem.line kind message

let problems_round_trip =
  Test.make ~name:"the compiler's messages are read back with their place, severity, code and text" ~count:(Pbt.count 500)
    ~print:(fun problems -> String.concat "" (List.map rendered problems))
    Gen.(list_size (int_range 0 5) problem)
    (fun problems -> Ocaml_output.problems ("Hint: a line before the first message\n" ^ String.concat "" (List.map rendered problems)) = problems)

let route =
  Gen.(
    let segment = oneof_list [ "users"; ":id"; "echo"; "health"; "a-b"; "**"; "" ] in
    let path = map (fun parts -> "/" ^ String.concat "/" parts) (list_size (int_range 0 3) segment) in
    let verb = oneof_list [ "get"; "post"; "put"; "delete"; "patch"; "any" ] in
    fix
      (fun self depth ->
        if depth = 0 then map (fun (verb, path) -> `Route (verb, path)) (pair verb path)
        else
          oneof_weighted
            [
              (3, map (fun (verb, path) -> `Route (verb, path)) (pair verb path));
              (1, map (fun (prefix, inner) -> `Scope (prefix, inner)) (pair path (list_size (int_range 0 3) (self (depth - 1)))));
            ])
      2)

let rec expected prefix = function
  | `Route (verb, path) -> [ (String.uppercase_ascii verb, Http_routes.joined prefix path) ]
  | `Scope (scope, inner) -> List.concat_map (expected (Http_routes.joined prefix scope)) inner

let rec dream noise = function
  | `Route (verb, path) -> Printf.sprintf "Dream.%s%s%S (fun _ -> Dream.html \"[x]\")" verb noise path
  | `Scope (prefix, inner) ->
      Printf.sprintf "Dream.scope %S [Dream.origin_referrer_check; (* ] *) Dream.logger] [\n  %s\n]" prefix
        (String.concat ";\n  " (List.map (dream noise) inner))

let routes_found =
  Test.make ~name:"the routes of a Dream router are found with the prefixes of their scopes" ~count:(Pbt.count 500)
    ~print:(fun (routes, noise) -> "let () = Dream.run @@ Dream.router [\n" ^ String.concat ";\n" (List.map (dream noise) routes) ^ "\n]")
    Gen.(pair (list_size (int_range 0 5) route) (oneof_list [ " "; "\n      "; " (* \"/no\" *) " ]))
    (fun (routes, noise) ->
      let text =
        "let quote = '\"'\nlet hidden = \"Dream.get \\\"/not\\\"\"\n(* Dream.post \"/commented\" *)\nlet () = Dream.run @@ Dream.router [\n"
        ^ String.concat ";\n" (List.map (dream noise) routes)
        ^ "\n]\n"
      in
      List.map (fun (found : Http_routes.route) -> (found.meth, found.path)) (Http_routes.routes text) = List.concat_map (expected "") routes)

let depends_scoped =
  Test.make ~name:"an .opam file's depends are read with their scope, filters and alternatives included" ~count:(Pbt.count 300)
    ~print:(fun packages -> String.concat " " (List.map (fun (name, scope) -> name ^ match scope with Ocaml_output.Test -> "{with-test}" | Direct | Transitive -> "") packages))
    Gen.(list_size (int_range 0 8) (pair (oneof_list [ "lwt"; "dune"; "ocaml"; "ppx_expect"; "conf-libev"; "uri" ]) (oneof_list [ Ocaml_output.Direct; Ocaml_output.Test ])))
    (fun packages ->
      let text =
        "opam-version: \"2.0\"\ndepends: [\n"
        ^ String.concat ""
            (List.mapi
               (fun index (name, scope) ->
                 match (scope, index mod 3) with
                 | Ocaml_output.Test, _ -> Printf.sprintf "  %S {with-test & >= \"1.0\"}  # tests\n" name
                 | _, 0 -> Printf.sprintf "  %S {>= \"4.13.0\"}\n" name
                 | _, _ -> Printf.sprintf "  %S\n" name)
               packages)
        ^ "]\nbuild: [[\"dune\" \"build\"]]\n"
      in
      Ocaml_output.depends text = packages)

let promoted_wrapped =
  Test.make ~name:"dune promote's report names every promoted file, however it wraps" ~count:(Pbt.count 300)
    ~print:(fun (paths, width) -> Printf.sprintf "%s at width %d" (String.concat ", " paths) width)
    Gen.(pair (list_size (int_range 0 4) (map (fun parts -> String.concat "/" parts ^ ".ml") (list_size (int_range 1 3) (oneof_list [ "example"; "3-router"; "health"; "test" ])))) (int_range 20 100))
    (fun (paths, width) ->
      let wrapped line =
        let words = String.split_on_char ' ' line in
        let lines, last =
          List.fold_left
            (fun (lines, current) word -> if current <> "" && String.length current + 1 + String.length word > width then (current :: lines, "  " ^ word) else (lines, if current = "" then word else current ^ " " ^ word))
            ([], "") words
        in
        String.concat "\n" (List.rev (last :: lines))
      in
      let report = String.concat "\n" (List.map (fun path -> wrapped (Printf.sprintf "Promoting _build/default/%s.corrected to %s." path path)) paths) in
      Ocaml_output.promoted report = paths)

let characters =
  Test.make ~name:"a compiler column in bytes becomes the editor's column in characters" ~count:(Pbt.count 500)
    ~print:(fun (before, after) -> Printf.sprintf "%S|%S" before after)
    Gen.(pair Pbt.utf8 Pbt.utf8)
    (fun (before, after) ->
      let clean text = String.concat "" (String.split_on_char '\r' (String.concat "" (String.split_on_char '\n' text))) in
      let before = clean before and after = clean after in
      let count text = Seq.fold_left (fun count _ -> count + 1) 0 (Seq.unfold (fun at -> if at >= String.length text then None else Some ((), at + Uchar.utf_decode_length (String.get_utf_8_uchar text at))) 0) in
      let problem =
        { Ocaml_output.path = "a.ml"; line = 2; column = String.length before + 1; end_line = 2; end_column = String.length before + String.length after + 1; severity = Error; code = None; message = "" }
      in
      let moved = Ocaml_output.in_characters ("first line\n" ^ before ^ after ^ "\nlast") problem in
      moved.column = count before + 1 && moved.end_column = count before + count after + 1)

let () = Pbt.run [ characters;  promoted_wrapped; environment_round_trip; environment_rejects; problems_round_trip; routes_found; depends_scoped ]
