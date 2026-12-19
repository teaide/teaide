type t = { name : Module_name.t; exposing : Exposing.t } [@@deriving eq, show]
type error = Headless | Unparsed | Misnamed of string [@@deriving eq, show]

let scanned source =
  let lexbuf = Lexing.from_string source in
  let state = ref `Start and opened = ref 0 and closed = ref 0 in
  let rec next lexbuf =
    match !state with
    | `Closed -> Parse.Parser.EOF
    | (`Start | `Named | `Open _) as now -> (
        match Parse.Lexer.token lexbuf with
        | Skip | Line_start _ -> next lexbuf
        | Token token -> (
            match (now, token) with
            | `Start, MODULE ->
                opened := lexbuf.lex_start_p.pos_cnum;
                state := `Named;
                token
            | `Start, _ -> (
                state := `Closed;
                Parse.Parser.EOF)
            | `Named, LPAREN ->
                state := `Open 1;
                token
            | `Open depth, LPAREN ->
                state := `Open (depth + 1);
                token
            | `Open 1, RPAREN ->
                closed := lexbuf.lex_curr_p.pos_cnum;
                state := `Closed;
                token
            | `Open depth, RPAREN ->
                state := `Open (depth - 1);
                token
            | (`Named | `Open _), _ -> token))
  in
  let named (located : string Data.Located.t) = located.thing in
  let item (exposed : Frontend.Exposing.exposed) =
    match exposed with
    | Lower name -> Result.map (fun name -> Exposing.Value name) (Result.map_error (fun _ -> `Header (Misnamed (named name))) (Lower.of_string (named name)))
    | Upper { name; privacy } ->
        Result.map
          (fun upper -> match privacy with Private -> Exposing.Type upper | Public _ -> Type_open upper)
          (Result.map_error (fun _ -> `Header (Misnamed (named name))) (Upper.of_string (named name)))
  in
  match Parse.Parser.prog next lexbuf with
  | exception (Parse.Parser.Error | Reporting.Error.Found _) -> Error (`Header Unparsed)
  | [ ModuleName name; Export exposed ] ->
      Result.bind
        (Result.map_error (fun _ -> `Header (Misnamed (named name))) (Module_name.of_string (named name)))
        (fun name ->
          Result.map
            (fun exposing -> ({ name; exposing }, (!opened, !closed)))
            (match exposed with
            | Open -> Ok Exposing.Everything
            | Explicit [] -> Error (`Header Unparsed)
            | Explicit (first :: rest) ->
                Result.bind (item first) (fun first ->
                    Result.map
                      (fun rest -> Exposing.Only (first, rest))
                      (List.fold_right (fun exposed kept -> Result.bind (item exposed) (fun item -> Result.map (List.cons item) kept)) rest (Ok [])))))
  | _ -> Error (`Header Headless)

let read source = Result.map fst (scanned source)

let renamed name source =
  Result.map
    (fun (header, (opened, closed)) ->
      String.sub source 0 opened ^ Print.header name header.exposing ^ String.sub source closed (String.length source - closed))
    (scanned source)
