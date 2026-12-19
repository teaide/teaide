type count = { scaled : int; statuses : int; labelled : int }

module Files = Map.Make (String)

type counts = count Files.t
type change = Rose of { file : string; was : count; now : count } | Fell of { file : string; was : count; now : count }

let none = { scaled = 0; statuses = 0; labelled = 0 }

let baseline text =
  String.split_on_char '\n' text
  |> List.filter (fun line -> String.trim line <> "" && not (String.starts_with ~prefix:"#" line))
  |> List.fold_left
       (fun read line ->
         Result.bind read (fun read ->
             Option.fold
               ~none:(Error (`By_number ("cannot read the line: " ^ line)))
               ~some:(fun (file, value) -> Ok (Files.add file value read))
               (Scanf.sscanf_opt line "%s %d %d %d" (fun file scaled statuses labelled -> (file, { scaled; statuses; labelled })))))
       (Ok Files.empty)

(** A number literal as written: whole, or with a point. *)
type literal = Whole of int | Real of float

let count ~file text =
  let scaled = ref 0 and statuses = ref 0 and labelled = ref 0 in
  let literal (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_constant { pconst_desc = Pconst_integer (digits, None); _ } -> Option.map (fun whole -> Whole whole) (int_of_string_opt digits)
    | Pexp_constant { pconst_desc = Pconst_float (digits, None); _ } -> Option.map (fun real -> Real real) (float_of_string_opt digits)
    | _ -> None
  in
  let coded digits = Option.bind (int_of_string_opt digits) (fun code -> match code >= 100 && code <= 599 with true -> Some () | false -> None) in
  let status_named name = List.mem name [ "status"; "code" ] in
  let rec of_status (expression : Parsetree.expression) =
    match expression.pexp_desc with
    | Pexp_ident { txt; _ } | Pexp_field (_, { txt; _ }) -> status_named (Longident.last txt)
    | Pexp_tuple parts -> List.exists (fun (_, part) -> of_status part) parts
    | Pexp_constraint (inner, _) -> of_status inner
    | _ -> false
  in
  let rec codes (pattern : Parsetree.pattern) =
    match pattern.ppat_desc with
    | Ppat_constant { pconst_desc = Pconst_integer (digits, None); _ } -> Option.fold ~none:0 ~some:(fun () -> 1) (coded digits)
    | Ppat_or (left, right) -> codes left + codes right
    | Ppat_tuple (parts, _) -> List.fold_left (fun sum (_, part) -> sum + codes part) 0 parts
    | Ppat_alias (inner, _) | Ppat_constraint (inner, _) -> codes inner
    | Ppat_construct (_, Some (_, inner)) -> codes inner
    | _ -> 0
  in
  let units = [ "timeout"; "seconds"; "ms"; "millis"; "idle"; "patience"; "every"; "bytes"; "port"; "after"; "delay"; "interval" ] in
  let expr (self : Ast_iterator.iterator) (expression : Parsetree.expression) =
    (match expression.pexp_desc with
    | Pexp_apply ({ pexp_desc = Pexp_ident { txt; _ }; _ }, arguments) -> (
        let operands = List.filter_map (fun (label, argument) -> match label with Asttypes.Nolabel -> Some argument | Labelled _ | Optional _ -> None) arguments in
        (match (Longident.flatten txt, operands) with
        | [ ("*" | "/" | "*." | "/.") ], [ left; right ] ->
            Option.iter
              (fun () -> incr scaled)
              (List.find_map (fun side -> match literal side with Some (Whole 1000) | Some (Real 1000.) -> Some () | Some _ | None -> None) [ left; right ])
        | [ ("=" | "<>" | "<" | ">" | "<=" | ">=") ], [ left; right ] -> (
            match (literal left, literal right) with
            | Some (Whole code), None when of_status right -> Option.iter (fun () -> incr statuses) (coded (string_of_int code))
            | None, Some (Whole code) when of_status left -> Option.iter (fun () -> incr statuses) (coded (string_of_int code))
            | _ -> ())
        | _ -> ());
        List.iter
          (fun (label, argument) ->
            match (label, literal argument) with
            | (Asttypes.Labelled name | Optional name), Some _ when List.mem name units -> incr labelled
            | _ -> ())
          arguments)
    | Pexp_match (scrutinee, cases) when of_status scrutinee ->
        statuses := !statuses + List.fold_left (fun sum (case : Parsetree.case) -> sum + codes case.pc_lhs) 0 cases
    | _ -> ());
    Ast_iterator.default_iterator.expr self expression
  in
  let pat (self : Ast_iterator.iterator) (pattern : Parsetree.pattern) =
    (match pattern.ppat_desc with
    | Ppat_record (fields, _) ->
        List.iter (fun (({ txt; _ } : Longident.t Location.loc), field) -> match status_named (Longident.last txt) with true -> statuses := !statuses + codes field | false -> ()) fields
    | _ -> ());
    Ast_iterator.default_iterator.pat self pattern
  in
  match Parse.implementation (Lexing.from_string text) with
  | exception _ -> Error (`By_number (file ^ " does not parse"))
  | structure ->
      let iterator = { Ast_iterator.default_iterator with expr; pat } in
      iterator.structure iterator structure;
      Ok { scaled = !scaled; statuses = !statuses; labelled = !labelled }

let counted files =
  List.fold_left
    (fun read (file, text) -> Result.bind read (fun read -> Result.map (fun found -> if found = none then read else Files.add file found read) (count ~file text)))
    (Ok Files.empty) files

let total counts =
  Files.fold
    (fun _ { scaled; statuses; labelled } sum -> { scaled = sum.scaled + scaled; statuses = sum.statuses + statuses; labelled = sum.labelled + labelled })
    counts none

let changes ~baseline counts =
  Files.merge (fun _ was now -> Some (Option.value ~default:none was, Option.value ~default:none now)) baseline counts
  |> Files.bindings
  |> List.filter_map (fun (file, (was, now)) ->
         match (now.scaled > was.scaled || now.statuses > was.statuses || now.labelled > was.labelled, was = now) with
         | true, _ -> Some (Rose { file; was; now })
         | false, true -> None
         | false, false -> Some (Fell { file; was; now }))

let to_baseline counts =
  String.concat ""
    (List.map (fun (file, { scaled; statuses; labelled }) -> Printf.sprintf "%s %d %d %d\n" file scaled statuses labelled) (Files.bindings counts))
