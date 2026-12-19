type column = Strings | Chars | Units | Bools | Derivable [@@deriving enumerate, to_string ~capitalize:"snake_case"]
type count = { strings : int; chars : int; units : int; bools : int; derivable : int }

module Files = Map.Make (String)

type counts = count Files.t
type change = Rose of { file : string; was : count; now : count } | Fell of { file : string; was : count; now : count }

(** A file or a folder, and the column of its values that is other people's syntax. *)
type allowance = { path : string; column : column }

type allowances = allowance list

let none = { strings = 0; chars = 0; units = 0; bools = 0; derivable = 0 }

let lines of_line text =
  String.split_on_char '\n' text
  |> List.filter (fun line -> String.trim line <> "" && not (String.starts_with ~prefix:"#" line))
  |> List.fold_left
       (fun read line ->
         Result.bind read (fun read ->
             Option.fold ~none:(Error (`By_value ("cannot read the line: " ^ line))) ~some:(fun value -> Ok (value :: read)) (of_line line)))
       (Ok [])

let allowances text =
  lines
    (fun line ->
      match String.split_on_char ' ' line with
      | path :: word :: (_ :: _ as reason) when String.trim (String.concat " " reason) <> "" ->
          Option.map (fun column -> { path; column }) (List.find_opt (fun column -> string_of_column column = word) all_of_column)
      | _ -> None)
    text

let baseline text =
  Result.map
    (List.fold_left (fun files (file, count) -> Files.add file count files) Files.empty)
    (lines
       (fun line ->
         Scanf.sscanf_opt line "%s %d %d %d %d %d" (fun file strings chars units bools derivable -> (file, { strings; chars; units; bools; derivable })))
       text)

let count ~file text =
  let strings = ref 0 and chars = ref 0 and units = ref 0 and bools = ref 0 and derivable = ref 0 in
  let constant (expression : Parsetree.expression) =
    match expression.pexp_desc with Pexp_constant { pconst_desc; _ } -> Some pconst_desc | _ -> None
  in
  let is_string expression = match constant expression with Some (Pconst_string _) -> true | Some _ | None -> false in
  let is_char expression = match constant expression with Some (Pconst_char _) -> true | Some _ | None -> false in
  let is_number expression = match constant expression with Some (Pconst_integer _ | Pconst_float _) -> true | Some _ | None -> false in
  let is_bool (expression : Parsetree.expression) =
    match expression.pexp_desc with Pexp_construct ({ txt = Lident ("true" | "false"); _ }, None) -> true | _ -> false
  in
  let named (expression : Parsetree.expression) =
    match expression.pexp_desc with Pexp_ident { txt; _ } -> Longident.flatten txt | _ -> []
  in
  let rec listed (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_construct ({ txt = Lident "[]"; _ }, None) -> Some []
    | Pexp_construct ({ txt = Lident "::"; _ }, Some { pexp_desc = Pexp_tuple [ (_, head); (_, tail) ]; _ }) -> Option.map (fun rest -> head :: rest) (listed tail)
    | _ -> None
  in
  let rec wrapped (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_construct (_, Some inner) | Pexp_variant (_, Some inner) -> is_string inner || wrapped inner
    | Pexp_tuple parts -> List.exists (fun (_, part) -> is_string part || wrapped part) parts
    | _ -> false
  in
  let rec joined (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_apply (operator, [ (Nolabel, left); (Nolabel, right) ]) when named operator = [ "^" ] ->
        is_string left || is_string right || joined left || joined right
    | _ -> false
  in
  let constructor (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_construct ({ txt = Lident name; _ }, None) -> not (List.mem name [ "true"; "false"; "[]"; "()" ])
    | Pexp_construct ({ txt = Ldot _; _ }, None) | Pexp_variant (_, None) -> true
    | _ -> false
  in
  let tabled (expression : Parsetree.expression) =
    constructor expression
    ||
    match expression.pexp_desc with
    | Pexp_tuple [ (_, left); (_, right) ] -> (is_string left && constructor right) || (constructor left && is_string right)
    | _ -> false
  in
  let rec positional (pattern : Parsetree.pattern) =
    match pattern.ppat_desc with
    | Ppat_construct ({ txt = Lident "::"; _ }, _) -> true
    | Ppat_or (left, right) -> positional left || positional right
    | Ppat_alias (inner, _) | Ppat_constraint (inner, _) -> positional inner
    | Ppat_tuple (parts, _) -> List.exists (fun (_, part) -> positional part) parts
    | _ -> false
  in
  let split (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_apply (callee, _) -> (
        match named callee with
        | [ "String"; "split_on_char" ] | [ "Str"; ("split" | "full_split" | "bounded_split") ] | [ "Re"; "split" ] -> true
        | _ -> false)
    | _ -> false
  in
  let derived name =
    List.mem name [ "equal"; "compare" ] || String.starts_with ~prefix:"equal_" name || String.starts_with ~prefix:"compare_" name
  in
  let expr (self : Ast_iterator.iterator) (expression : Parsetree.expression) =
    (match expression.pexp_desc with
    | Pexp_apply (callee, arguments) -> (
        let operands = List.filter_map (fun (label, argument) -> match label with Asttypes.Nolabel -> Some argument | Labelled _ | Optional _ -> None) arguments in
        List.iter (fun (_, argument) -> if is_bool argument then incr bools) arguments;
        match (named callee, operands) with
        | [ "List"; ("mem" | "memq") ], _ ->
            if List.exists (fun operand -> is_string operand || Option.fold ~none:false ~some:(List.exists is_string) (listed operand)) operands then incr strings
        | [ "List"; ("assoc" | "assoc_opt" | "mem_assoc" | "remove_assoc" | "assq" | "assq_opt") ], key :: _ -> if is_string key then incr strings
        | [ ("=" | "<>" | "==" | "!=") ], [ left; right ] ->
            if wrapped left || wrapped right then incr strings;
            if is_char left || is_char right then incr chars
        | [ ("=" | "<>") ], [ only ] -> if is_string only then incr strings
        | [ ("<" | ">" | "<=" | ">=") ], [ left; right ] -> if is_char left || is_char right then incr chars
        | [ "Char"; ("equal" | "compare") ], operands -> if List.exists is_char operands then incr chars
        | [ "^" ], left :: _ -> (
            match constant left with Some (Pconst_string (text, _, _)) when String.ends_with ~suffix:":" text -> incr strings | Some _ | None -> ())
        | ([ "String"; ("starts_with" | "ends_with") ] | [ "Stdlib"; "String"; ("starts_with" | "ends_with") ]), _ ->
            if List.exists (fun (label, argument) -> match label with Asttypes.Labelled ("prefix" | "suffix") -> joined argument | Nolabel | Labelled _ | Optional _ -> false) arguments
            then incr strings
        | ([ "Lwt_unix"; ("sleep" | "timeout" | "with_timeout") ] | [ "Unix"; ("sleep" | "sleepf" | "alarm") ] | [ "Thread"; "delay" ]), first :: _ ->
            if is_number first then incr units
        | _ -> ())
    | Pexp_match (scrutinee, cases) when split scrutinee -> if List.exists (fun (case : Parsetree.case) -> positional case.pc_lhs) cases then incr strings
    | _ -> ());
    Ast_iterator.default_iterator.expr self expression
  in
  let pat (self : Ast_iterator.iterator) (pattern : Parsetree.pattern) =
    (match pattern.ppat_desc with
    | Ppat_constant { pconst_desc = Pconst_char _; _ } | Ppat_interval ({ pconst_desc = Pconst_char _; _ }, _) -> incr chars
    | _ -> ());
    Ast_iterator.default_iterator.pat self pattern
  in
  let value_binding (self : Ast_iterator.iterator) (binding : Parsetree.value_binding) =
    (match (binding.pvb_pat.ppat_desc, listed binding.pvb_expr) with
    | Ppat_var { txt; _ }, _ when derived txt -> incr derivable
    | _, Some (_ :: _ :: _ as elements) when List.for_all tabled elements -> incr derivable
    | _ -> ());
    Ast_iterator.default_iterator.value_binding self binding
  in
  match Parse.implementation (Lexing.from_string text) with
  | exception _ -> Error (`By_value (file ^ " does not parse"))
  | structure ->
      let iterator = { Ast_iterator.default_iterator with expr; pat; value_binding } in
      iterator.structure iterator structure;
      Ok { strings = !strings; chars = !chars; units = !units; bools = !bools; derivable = !derivable }

let counted allowances files =
  let within file { path; _ } = file = path || String.starts_with ~prefix:(path ^ "/") file in
  let kept file count =
    List.fold_left
      (fun count ({ column; _ } as allowance) ->
        match (within file allowance, column) with
        | false, _ -> count
        | true, Strings -> { count with strings = 0 }
        | true, Chars -> { count with chars = 0 }
        | true, Units -> { count with units = 0 }
        | true, Bools -> { count with bools = 0 }
        | true, Derivable -> { count with derivable = 0 })
      count allowances
  in
  List.fold_left
    (fun read (file, text) ->
      Result.bind read (fun read -> Result.map (fun found -> match kept file found = none with true -> read | false -> Files.add file (kept file found) read) (count ~file text)))
    (Ok Files.empty) files

let total counts =
  Files.fold
    (fun _ count sum ->
      {
        strings = sum.strings + count.strings;
        chars = sum.chars + count.chars;
        units = sum.units + count.units;
        bools = sum.bools + count.bools;
        derivable = sum.derivable + count.derivable;
      })
    counts none

let changes ~baseline counts =
  let rose was now = now.strings > was.strings || now.chars > was.chars || now.units > was.units || now.bools > was.bools || now.derivable > was.derivable in
  Files.merge (fun _ was now -> Some (Option.value ~default:none was, Option.value ~default:none now)) baseline counts
  |> Files.bindings
  |> List.filter_map (fun (file, (was, now)) ->
         match (rose was now, was = now) with
         | true, _ -> Some (Rose { file; was; now })
         | false, true -> None
         | false, false -> Some (Fell { file; was; now }))

let to_baseline counts =
  String.concat ""
    (List.map
       (fun (file, { strings; chars; units; bools; derivable }) -> Printf.sprintf "%s %d %d %d %d %d\n" file strings chars units bools derivable)
       (Files.bindings counts))
