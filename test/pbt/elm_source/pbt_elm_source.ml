(* The Elm source tree against Dartea's own lexer and parser. *)
open QCheck2
open Elm_source

let alnum = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range 'A' 'Z'; char_range '0' '9'; pure '_' ]) (int_range 0 6))
let lower = Gen.(oneof [ oneof_list [ "value"; "toMsg"; "a"; "typedRecord"; "x1"; "type_"; "of_"; "where_" ]; map (fun rest -> "v" ^ rest) alnum ] |> map Lower.known)
let upper_text = Gen.(oneof [ oneof_list [ "Just"; "Nothing"; "Decode"; "Type"; "Of"; "X_1" ]; map (fun rest -> "U" ^ rest) alnum ])
let upper = Gen.map Upper.known upper_text
let module_name = Gen.(map (fun segments -> Module_name.known (String.concat "." segments)) (list_size (int_range 1 3) upper_text))
let text = Gen.(oneof [ Pbt.utf8; string_size ~gen:char (int_range 0 12); oneof_list [ "{-"; "-}"; "{-| -}"; "\"\"\""; "`"; "\\u{41}"; "-"; "{"; "}" ] ])
let finite = Gen.(map (fun value -> Option.get (Expr.Finite.of_float value)) (oneof [ float_range (-1e6) 1e6; oneof_list [ 0.; -0.; 1e300; 5e-324; 1e15; 123456789012345678.; -2.5 ] ]))

let pattern =
  Gen.(
    sized_size (int_range 0 2)
      (fix (fun self depth ->
           let leaf = oneof [ map (fun name -> Pattern.Variable name) lower; pure Pattern.Anything; map (fun name -> Pattern.Constructor { qualifier = None; name; arguments = [] }) upper ] in
           match depth with
           | 0 -> leaf
           | _ ->
               oneof
                 [
                   leaf;
                   map3 (fun qualifier name arguments -> Pattern.Constructor { qualifier; name; arguments }) (option module_name) upper (list_size (int_range 1 2) (self (depth - 1)));
                 ])))

let type_ =
  Gen.(
    sized_size (int_range 0 3)
      (fix (fun self depth ->
           let leaf =
             oneof [ map (fun name -> Type.Variable name) lower; pure Type.Unit; map2 (fun qualifier name -> Type.Named { qualifier; name; arguments = [] }) (option module_name) upper ]
           in
           match depth with
           | 0 -> leaf
           | _ ->
               let inner = self (depth - 1) in
               oneof
                 [
                   leaf;
                   map3 (fun qualifier name arguments -> Type.Named { qualifier; name; arguments }) (option module_name) upper (list_size (int_range 1 2) inner);
                   map2 (fun argument result -> Type.Function (argument, result)) inner inner;
                   map (fun fields -> Type.Record fields) (list_size (int_range 0 3) (pair lower inner));
                 ])))

let expr =
  Gen.(
    sized_size (int_range 0 4)
      (fix (fun self depth ->
           let leaf =
             oneof
               [
                 map (fun name -> Expr.Variable name) lower;
                 map2 (fun qualifier name -> Expr.Value (qualifier, name)) module_name lower;
                 map2 (fun qualifier name -> Expr.Constructor { qualifier; name }) (option module_name) upper;
                 map2 (fun record field -> Expr.Field (record, field)) lower lower;
                 map (fun text -> Expr.String text) text;
                 map (fun value -> Expr.Int value) (oneof [ int_small; int; pure min_int; map Int.neg int_small ]);
                 map (fun value -> Expr.Float value) finite;
                 pure (Expr.Record []);
                 pure (Expr.List []);
               ]
           in
           match depth with
           | 0 -> leaf
           | _ ->
               let inner = self (depth - 1) and some = list_size (int_range 0 3) (self (depth - 1)) in
               oneof_weighted
                 [
                   (3, leaf);
                   (2, map3 (fun f first rest -> Expr.Apply (f, first, rest)) inner inner some);
                   (1, map2 (fun left right -> Expr.Append (left, right)) inner inner);
                   (1, map3 (fun head first rest -> Expr.Pipe (head, first, rest)) inner inner some);
                   (1, map (fun fields -> Expr.Record fields) (list_size (int_range 1 4) (pair lower inner)));
                   (1, map (fun items -> Expr.List items) some);
                   (1, map3 (fun first second third -> Expr.Tuple (first, second, third)) inner inner (option inner));
                   (1, map3 (fun first rest body -> Expr.Lambda (first, rest, body)) pattern (list_size (int_range 0 2) pattern) inner);
                   (1, map3 (fun scrutinee first rest -> Expr.Case (scrutinee, first, rest)) inner (pair pattern inner) (list_size (int_range 0 2) (pair pattern inner)));
                   (1, map3 (fun first rest body -> Expr.Let (first, rest, body)) (pair lower inner) (list_size (int_range 0 2) (pair lower inner)) inner);
                 ])))

let declaration =
  Gen.(
    oneof
      [
        map3
          (fun (doc, annotation) (name, arguments) body -> Declaration.Value { doc; annotation; name; arguments; body })
          (pair (option text) (option type_))
          (pair lower (list_size (int_range 0 2) pattern))
          expr;
        map3 (fun doc name body -> Declaration.Alias { doc; name; body }) (option text) upper type_;
        map3
          (fun doc name (first, rest) -> Declaration.Custom { doc; name; constructors = (first, rest) })
          (option text) upper
          (pair
             (map2 (fun name arguments -> { Declaration.name; arguments }) upper (list_size (int_range 0 2) type_))
             (list_size (int_range 0 3) (map2 (fun name arguments -> { Declaration.name; arguments }) upper (list_size (int_range 0 2) type_))));
        map (fun text -> Declaration.Comment text) text;
      ])

let exposing =
  let item = Gen.(oneof [ map (fun name -> Exposing.Value name) lower; map (fun name -> Exposing.Type name) upper; map (fun name -> Exposing.Type_open name) upper ]) in
  Gen.(oneof [ pure Exposing.Everything; map2 (fun first rest -> Exposing.Only (first, rest)) item (list_size (int_range 0 4) item) ])

let file =
  Gen.(
    map3
      (fun (name, exposing) (doc, imports) declarations -> { File.name; exposing; doc; imports; declarations })
      (pair module_name exposing)
      (pair (option text)
         (list_size (int_range 0 4) (map3 (fun name alias exposing -> { Import.name; alias; exposing }) module_name (option upper) (option exposing))))
      (list_size (int_range 0 5) declaration))

let parsed source = Parse.Main.parse ~file:"Printed.elm" source

let lexed text =
  let lexbuf = Lexing.from_string text in
  let rec tokens kept =
    match Parse.Lexer.token lexbuf with
    | Skip | Line_start _ -> tokens kept
    | Token Parse.Parser.EOF -> Some (List.rev kept)
    | Token token -> tokens (token :: kept)
    | exception Reporting.Error.Found _ -> None
  in
  tokens []

let words = Gen.(oneof [ alnum; map (String.concat "") (list_size (int_range 0 4) (oneof [ alnum; oneof_list [ "."; "-"; " "; "é"; "1"; "_" ]; map Keyword.to_string (oneof_list Keyword.all) ])) ])

let () =
  Pbt.run
    [
      Test.make ~name:"every module printed from the tree parses with Dartea's parser" ~count:(Pbt.count 500) ~print:File.print file (fun file ->
          match parsed (File.print file) with Ok _ -> true | Error _ -> Test.fail_reportf "Dartea refused:\n%s" (File.print file));
      Test.make ~name:"a string literal printed anywhere reads back as the string it was" ~count:(Pbt.count 1000) ~print:String.escaped text (fun text ->
          let source =
            File.print
              {
                name = Module_name.known "Literal";
                exposing = Everything;
                doc = None;
                imports = [];
                declarations = [ Value { doc = None; annotation = None; name = Lower.known "x"; arguments = []; body = String text } ];
              }
          in
          match parsed source with
          | Ok [ ModuleName _; Export _; Top_declaration { body_part = { expr = { thing = Expr_string read; _ }; _ }; _ } ] -> String.equal read text
          | Ok _ | Error _ -> Test.fail_reportf "did not read back:\n%s" source);
      Test.make ~name:"the header reader gives back the printed name and exposing, and a renamed header changes only the name" ~count:(Pbt.count 500)
        ~print:QCheck2.Print.(pair File.print Module_name.show)
        Gen.(pair file module_name)
        (fun (file, renamed) ->
          let source = File.print file in
          (match Header.read source with
          | Ok header -> Module_name.equal header.name file.name && Exposing.equal header.exposing file.exposing
          | Error (`Header error) -> Test.fail_reportf "unread: %s" (Header.show_error error))
          && Result.equal ~ok:String.equal ~error:( = ) (Header.renamed renamed source) (Ok (File.print { file with name = renamed })));
      Test.make ~name:"no keyword is a name of any kind" ~count:1 Gen.unit (fun () ->
          List.for_all
            (fun keyword ->
              let word = Keyword.to_string keyword in
              Lower.of_string word = Error (`Lower (Lower.Reserved keyword))
              && Upper.of_string word = Error (`Upper (Upper.Misshaped word))
              && Module_name.of_string word = Error (`Module_name (Module_name.Misshaped word)))
            Keyword.all);
      Test.make ~name:"a lowercase name is exactly what Dartea lexes as one lowercase name, keywords left out" ~count:(Pbt.count 2000) ~print:String.escaped words (fun text ->
          let keyword = List.exists (fun keyword -> Keyword.to_string keyword = text) Keyword.all in
          match (Lower.of_string text, lexed text) with
          | Ok name, Some [ LCNAME read ] -> String.equal (Lower.to_string name) read && String.equal read text && not keyword
          | Ok _, _ -> false
          | Error (`Lower (Lower.Reserved _)), _ -> keyword
          | Error (`Lower (Lower.Misshaped _)), Some [ LCNAME read ] -> keyword || not (String.equal read text)
          | Error (`Lower (Lower.Misshaped _)), _ -> true);
      Test.make ~name:"a capitalised name and a module name are exactly what Dartea lexes as one" ~count:(Pbt.count 2000) ~print:String.escaped
        Gen.(oneof [ words; map String.capitalize_ascii words ])
        (fun text ->
          (match (Upper.of_string text, lexed text) with
          | Ok name, Some [ UCNAME read ] -> String.equal (Upper.to_string name) read && String.equal read text
          | Ok _, _ -> false
          | Error _, Some [ UCNAME read ] -> not (String.equal read text)
          | Error _, _ -> true)
          &&
          match (Module_name.of_string text, lexed text) with
          | Ok name, Some [ (UCNAME read | UCNAME_PATH read) ] -> String.equal (Module_name.to_string name) read && String.equal read text
          | Ok _, _ -> false
          | Error _, Some [ (UCNAME read | UCNAME_PATH read) ] -> not (String.equal read text)
          | Error _, _ -> true);
    ]
