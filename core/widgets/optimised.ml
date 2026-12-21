type t = Free of (string * string) list
type use = { module_name : string; named : string; line : int; column : int }

let of_modules modules =
  let uses (module_name, source) =
    let lexbuf = Lexing.from_string source in
    let at named = { module_name; named; line = lexbuf.lex_start_p.pos_lnum; column = lexbuf.lex_start_p.pos_cnum - lexbuf.lex_start_p.pos_bol } in
    let debug qualified = Option.bind (String.rindex_opt qualified '.') (fun dot -> match String.sub qualified 0 dot with "Debug" -> Some qualified | _ -> None) in
    let rec next after found =
      match Parse.Lexer.token lexbuf with
      | exception _ -> List.rev found
      | token -> (
      match (after, token) with
      | _, Token EOF -> List.rev found
      | `Import, Token (UCNAME ("Debug" as named)) -> next `Other (at named :: found)
      | _, Token (QUAL_LCNAME qualified) -> next `Other (Option.fold ~none:found ~some:(fun named -> at named :: found) (debug qualified))
      | _, Token IMPORT -> next `Import found
      | _, Token _ -> next `Other found
      | _, (Line_start _ | Skip) -> next after found)
    in
    next `Other []
  in
  match List.concat_map uses modules with [] -> Ok (Free modules) | first :: rest -> Error (first, rest)

let modules (Free modules) = modules

let report modules (first, rest) =
  let shown (use : use) =
    let text = Option.value ~default:"" (List.assoc_opt use.module_name modules) in
    let line = Option.value ~default:"" (List.nth_opt (String.split_on_char '\n' text) (use.line - 1)) in
    let number = string_of_int use.line in
    Printf.sprintf "%s| %s\n%s%s" number line (String.make (String.length number + 2 + use.column) ' ') (String.make (String.length use.named) '^')
  in
  let file = first.module_name ^ ".elm" and title = "-- DEBUG REMAINS " in
  String.concat "\n"
    [
      title ^ String.make (max 3 (80 - String.length title - String.length file - 1)) '-' ^ " " ^ file;
      "";
      "Widgets have no `Debug` module: they run optimised, as `elm make --optimize` builds them, and it refuses `Debug`. This module uses it:";
      "";
      String.concat "\n\n" (List.map shown (first :: rest));
      "";
      "Remove every use of `Debug`: show a value with a function of its own type (`String.fromInt`, `String.fromFloat`, a `case` on its constructors), and key a list by text or a number the item already gives, or by its position.";
    ]
