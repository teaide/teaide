let lines raw =
  let n = String.length raw in
  let plain = Buffer.create n in
  let rec skip i = if i >= n then n else match raw.[i] with '\x40' .. '\x7e' -> i + 1 | _ -> skip (i + 1) in
  let rec walk i =
    if i < n then
      match raw.[i] with
      | '\x1b' when i + 1 < n && raw.[i + 1] = '[' -> walk (skip (i + 2))
      | '\x1b' -> walk (i + 2)
      | '\r' -> walk (i + 1)
      | c ->
          Buffer.add_char plain c;
          walk (i + 1)
  in
  walk 0;
  String.split_on_char '\n' (Buffer.contents plain)

let stripped text =
  let rec ending j = if j > 0 && String.contains " \t\n" text.[j - 1] then ending (j - 1) else j in
  let rec opening i = if i < String.length text && String.contains " \t\n" text.[i] then opening (i + 1) else i in
  let last = ending (String.length text) in
  let first = min last (opening 0) in
  String.sub text first (last - first)

let after ~prefix text =
  if String.starts_with ~prefix text then Some (String.sub text (String.length prefix) (String.length text - String.length prefix)) else None

let message text =
  let frame line = String.starts_with ~prefix:"at " (String.trim line) in
  let rec kept = function [] -> [] | line :: _ when frame line -> [] | line :: rest -> line :: kept rest in
  let shown = stripped (String.concat "\n" (kept (lines text))) in
  if String.length shown > 4000 then String.sub shown 0 4000 else shown

let compared text =
  let all = lines text in
  let diffed =
    let rec header = function
      | [] -> None
      | line :: rest when String.starts_with ~prefix:"- Expected" (String.trim line) -> (
          match rest with
          | next :: body when String.starts_with ~prefix:"+ Received" (String.trim next) -> Some body
          | _ -> header rest)
      | _ :: rest -> header rest
    in
    Option.bind (header all) (fun body ->
        let rec taken expected actual = function
          | [] -> (expected, actual)
          | "" :: rest when expected = [] && actual = [] -> taken expected actual rest
          | line :: _ when String.trim line = "" || String.starts_with ~prefix:"at " (String.trim line) -> (expected, actual)
          | line :: rest -> (
              let body = if String.length line >= 2 then String.sub line 2 (String.length line - 2) else "" in
              match line.[0] with
              | '-' -> taken (body :: expected) actual rest
              | '+' -> taken expected (body :: actual) rest
              | _ -> taken (body :: expected) (body :: actual) rest)
        in
        match taken [] [] body with
        | [], [] -> None
        | expected, actual -> Some { Tests_case.expected = String.concat "\n" (List.rev expected); actual = String.concat "\n" (List.rev actual) })
  in
  let labelled =
    let value label =
      List.find_map
        (fun line ->
          Option.map
            (fun rest ->
              let rest = String.trim rest in
              let n = String.length rest in
              if n >= 2 && rest.[0] = '`' && rest.[n - 1] = '\'' then String.sub rest 1 (n - 2) else rest)
            (after ~prefix:label (String.trim line)))
        all
    in
    Option.bind (value "Expected:") (fun expected ->
        Option.map (fun actual -> { Tests_case.expected; actual }) (List.find_map value [ "Received:"; "Actual:"; "Got:" ]))
  in
  let but_was =
    List.find_map
      (fun line ->
        let lowered = String.lowercase_ascii line in
        let find word from =
          let size = String.length word in
          let rec at i = if i + size > String.length lowered then None else if String.sub lowered i size = word then Some i else at (i + 1) in
          at from
        in
        Option.bind (find "expected:" 0) (fun start ->
            Option.bind (find "but was:" start) (fun middle ->
                let inner text =
                  let text = String.trim text in
                  let n = String.length text in
                  if n >= 2 && text.[0] = '<' && text.[n - 1] = '>' then String.sub text 1 (n - 2) else text
                in
                Some
                  {
                    Tests_case.expected = inner (String.sub line (start + 9) (middle - start - 9));
                    actual = inner (String.sub line (middle + 8) (String.length line - middle - 8));
                  })))
      all
  in
  let asserted =
    List.find_map
      (fun line ->
        Option.bind
          (List.find_map (fun prefix -> after ~prefix (String.trim line)) [ "AssertionError: assert "; "E       assert "; "assert " ])
          (fun claim ->
            let rec split i =
              if i + 4 > String.length claim then None
              else if String.sub claim i 4 = " == " then
                Some { Tests_case.actual = String.sub claim 0 i; expected = String.sub claim (i + 4) (String.length claim - i - 4) }
              else split (i + 1)
            in
            split 0))
      all
  in
  List.find_map Fun.id [ diffed; labelled; but_was; asserted ]

(** An S-expression of a dune file: an atom (quoted strings unquoted) or a list. *)
module Sexp = struct
  type t = Atom of string | List of t list

  let parse text =
    let n = String.length text in
    let rec blank i =
      if i >= n then i
      else
        match text.[i] with
        | ' ' | '\t' | '\n' | '\r' -> blank (i + 1)
        | ';' -> blank (Option.fold ~none:n ~some:succ (String.index_from_opt text i '\n'))
        | '#' when i + 1 < n && text.[i + 1] = '|' ->
            let rec close j = if j + 1 >= n then n else if text.[j] = '|' && text.[j + 1] = '#' then j + 2 else close (j + 1) in
            blank (close (i + 2))
        | _ -> i
    in
    let rec value i =
      let i = blank i in
      if i >= n then None
      else
        match text.[i] with
        | '(' ->
            let rec items i acc =
              let i = blank i in
              if i >= n then Some (List (List.rev acc), n)
              else if text.[i] = ')' then Some (List (List.rev acc), i + 1)
              else Option.fold ~none:(Some (List (List.rev acc), n)) ~some:(fun (item, next) -> items next (item :: acc)) (value i)
            in
            items (i + 1) []
        | ')' -> None
        | '"' ->
            let buffer = Buffer.create 16 in
            let rec quoted j =
              if j >= n then n
              else
                match text.[j] with
                | '"' -> j + 1
                | '\\' when j + 1 < n ->
                    Buffer.add_char buffer (match text.[j + 1] with 'n' -> '\n' | 't' -> '\t' | c -> c);
                    quoted (j + 2)
                | c ->
                    Buffer.add_char buffer c;
                    quoted (j + 1)
            in
            let next = quoted (i + 1) in
            Some (Atom (Buffer.contents buffer), next)
        | _ ->
            let rec atom j = if j < n && not (String.contains " \t\n\r()\";" text.[j]) then atom (j + 1) else j in
            let j = atom i in
            Some (Atom (String.sub text i (j - i)), j)
    in
    let rec all i acc =
      if i >= n then List.rev acc
      else
        match value i with
        | Some (item, next) when next > i -> all next (item :: acc)
        | Some _ | None -> List.rev acc
    in
    all 0 []

  let field key = function
    | List (Atom head :: items) when head = key -> Some items
    | Atom _ | List _ -> None

  let atoms items = List.filter_map (function Atom text -> Some text | List _ -> None) items
end
