type count = { matched : int; compared : int }

module Files = Map.Make (String)

type counts = count Files.t
type change = Rose of { file : string; was : count; now : count } | Fell of { file : string; was : count; now : count }
type allowances = string Files.t

let none = { matched = 0; compared = 0 }

let lines of_line text =
  String.split_on_char '\n' text
  |> List.filter (fun line -> String.trim line <> "" && not (String.starts_with ~prefix:"#" line))
  |> List.fold_left
       (fun read line ->
         Result.bind read (fun read ->
             Option.fold ~none:(Error (`By_string ("cannot read the line: " ^ line))) ~some:(fun (file, value) -> Ok (Files.add file value read)) (of_line line)))
       (Ok Files.empty)

let allowances text =
  lines
    (fun line ->
      Option.bind (String.index_opt line ' ') (fun at ->
          match String.trim (String.sub line at (String.length line - at)) with "" -> None | reason -> Some (String.sub line 0 at, reason)))
    text

let baseline text = lines (fun line -> Scanf.sscanf_opt line "%s %d %d" (fun file matched compared -> (file, { matched; compared }))) text

let count ~file text =
  let matched = ref 0 and compared = ref 0 in
  let expr (self : Ast_iterator.iterator) (expression : Parsetree.expression) =
    (match expression.pexp_desc with
    | Pexp_apply ({ pexp_desc = Pexp_ident { txt; _ }; _ }, arguments) -> (
        match (Longident.flatten txt, arguments) with
        | ( ([ ("=" | "<>") ] | [ "String"; "equal" ] | [ "Stdlib"; "String"; "equal" ]),
            ( [ (Nolabel, { pexp_desc = Pexp_constant { pconst_desc = Pconst_string _; _ }; _ }); (Nolabel, _) ]
            | [ (Nolabel, _); (Nolabel, { pexp_desc = Pexp_constant { pconst_desc = Pconst_string _; _ }; _ }) ] ) ) ->
            incr compared
        | ([ "String"; ("starts_with" | "ends_with") ] | [ "Stdlib"; "String"; ("starts_with" | "ends_with") ]), _ ->
            Option.iter
              (fun () -> incr compared)
              (List.find_map
                 (fun (label, (argument : Parsetree.expression)) ->
                   match (label, argument.pexp_desc) with
                   | Asttypes.Labelled ("prefix" | "suffix"), Pexp_constant { pconst_desc = Pconst_string _; _ } -> Some ()
                   | _ -> None)
                 arguments)
        | _ -> ())
    | _ -> ());
    Ast_iterator.default_iterator.expr self expression
  in
  let pat (self : Ast_iterator.iterator) (pattern : Parsetree.pattern) =
    (match pattern.ppat_desc with Ppat_constant { pconst_desc = Pconst_string _; _ } -> incr matched | _ -> ());
    Ast_iterator.default_iterator.pat self pattern
  in
  match Parse.implementation (Lexing.from_string text) with
  | exception _ -> Error (`By_string (file ^ " does not parse"))
  | structure ->
      let iterator = { Ast_iterator.default_iterator with expr; pat } in
      iterator.structure iterator structure;
      Ok { matched = !matched; compared = !compared }

let counted allowances files =
  List.fold_left
    (fun read (file, text) ->
      Result.bind read (fun read ->
          match Files.mem file allowances with
          | true -> Ok read
          | false -> Result.map (fun found -> if found = none then read else Files.add file found read) (count ~file text)))
    (Ok Files.empty) files

let total counts = Files.fold (fun _ { matched; compared } sum -> { matched = sum.matched + matched; compared = sum.compared + compared }) counts none

let changes ~baseline counts =
  Files.merge (fun _ was now -> Some (Option.value ~default:none was, Option.value ~default:none now)) baseline counts
  |> Files.bindings
  |> List.filter_map (fun (file, (was, now)) ->
         match (now.matched > was.matched || now.compared > was.compared, was = now) with
         | true, _ -> Some (Rose { file; was; now })
         | false, true -> None
         | false, false -> Some (Fell { file; was; now }))

let to_baseline counts = String.concat "" (List.map (fun (file, { matched; compared }) -> Printf.sprintf "%s %d %d\n" file matched compared) (Files.bindings counts))
