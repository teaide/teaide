type count = { built : int; taken : int }

module Files = Map.Make (String)

type counts = count Files.t
type change = Rose of { file : string; was : count; now : count } | Fell of { file : string; was : count; now : count }
type allowances = string Files.t

let none = { built = 0; taken = 0 }

let lines of_line text =
  String.split_on_char '\n' text
  |> List.filter (fun line -> String.trim line <> "" && not (String.starts_with ~prefix:"#" line))
  |> List.fold_left
       (fun read line ->
         Result.bind read (fun read -> Option.fold ~none:(Error (`By_hand ("cannot read the line: " ^ line))) ~some:(fun (file, value) -> Ok (Files.add file value read)) (of_line line)))
       (Ok Files.empty)

let allowances text =
  lines
    (fun line ->
      Option.bind (String.index_opt line ' ') (fun at ->
          match String.trim (String.sub line at (String.length line - at)) with "" -> None | reason -> Some (String.sub line 0 at, reason)))
    text

let baseline text = lines (fun line -> Scanf.sscanf_opt line "%s %d %d" (fun file built taken -> (file, { built; taken }))) text

let count ~file text =
  let built = ref 0 and taken = ref 0 in
  let expr (self : Ast_iterator.iterator) (expression : Parsetree.expression) =
    (match expression.pexp_desc with
    | Pexp_variant (("Null" | "Bool" | "Int" | "Intlit" | "Float" | "String" | "List" | "Assoc" | "Tuple" | "Variant"), _) -> incr built
    | Pexp_coerce (_, _, { ptyp_desc = Ptyp_constr ({ txt; _ }, _); _ }) when List.mem "Yojson" (Longident.flatten txt) -> incr built
    | Pexp_ident { txt; _ } when List.mem "Util" (Longident.flatten txt) -> incr taken
    | Pexp_apply ({ pexp_desc = Pexp_ident { txt; _ }; _ }, (Nolabel, { pexp_desc = Pexp_constant { pconst_desc = Pconst_string _; _ }; _ }) :: _)
      when List.mem (Longident.last txt) [ "member"; "assoc"; "assoc_opt"; "mem_assoc" ] && not (List.mem "Util" (Longident.flatten txt)) ->
        incr taken
    | _ -> ());
    Ast_iterator.default_iterator.expr self expression
  in
  let pat (self : Ast_iterator.iterator) (pattern : Parsetree.pattern) =
    (match pattern.ppat_desc with
    | Ppat_variant (("Null" | "Bool" | "Int" | "Intlit" | "Float" | "String" | "List" | "Assoc" | "Tuple" | "Variant"), _) -> incr taken
    | _ -> ());
    Ast_iterator.default_iterator.pat self pattern
  in
  match Parse.implementation (Lexing.from_string text) with
  | exception _ -> Error (`By_hand (file ^ " does not parse"))
  | structure ->
      let iterator = { Ast_iterator.default_iterator with expr; pat } in
      iterator.structure iterator structure;
      Ok { built = !built; taken = !taken }

let counted allowances files =
  List.fold_left
    (fun read (file, text) ->
      Result.bind read (fun read ->
          match Files.mem file allowances with
          | true -> Ok read
          | false -> Result.map (fun found -> if found = none then read else Files.add file found read) (count ~file text)))
    (Ok Files.empty) files

let total counts = Files.fold (fun _ { built; taken } sum -> { built = sum.built + built; taken = sum.taken + taken }) counts none

let changes ~baseline counts =
  Files.merge (fun _ was now -> Some (Option.value ~default:none was, Option.value ~default:none now)) baseline counts
  |> Files.bindings
  |> List.filter_map (fun (file, (was, now)) ->
         match now.built > was.built || now.taken > was.taken with
         | true -> Some (Rose { file; was; now })
         | false -> if was = now then None else Some (Fell { file; was; now }))

let to_baseline counts = String.concat "" (List.map (fun (file, { built; taken }) -> Printf.sprintf "%s %d %d\n" file built taken) (Files.bindings counts))
