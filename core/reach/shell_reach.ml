type change =
  | Writes_into of string
  | Removes of string
  | Moves of string
  | Temp_outside of string
  | Git_writes of string
  | Sqlite_unchecked
  | Runs of string
  | Unfollowed of string

type t = Reads | Changes of change

(** A piece of a word: text, a variable's value, or what a command substitution prints. *)
type part = Text of string | Var of string | Sub of string

(** Whether any of a word was quoted, which keeps a here-document's body from expanding. *)
type quoting = Bare | Quoted

type word = { parts : part list; quoting : quoting }

(** What joins a command to the one before it. *)
type joint = Seq | And | Or | Pipe

(** Where a redirect points: a file written or read, another descriptor, or a here-document's lines. *)
type redirect = Into of word | From of word | Dup | Here of string list

type token = Word of word | Joint of joint | Out | In | Dups | Body of int
type command = { assigns : (string * word) list; words : word list; redirects : redirect list }

(** A program or builtin this reading knows, by the name a command calls it. *)
module Program = struct
  type t =
    | Ls [@name "ls"]
    | Cat [@name "cat"]
    | Head [@name "head"]
    | Tail [@name "tail"]
    | Wc [@name "wc"]
    | Pwd [@name "pwd"]
    | Which [@name "which"]
    | File [@name "file"]
    | Stat [@name "stat"]
    | Du [@name "du"]
    | Df [@name "df"]
    | Grep [@name "grep"]
    | Egrep [@name "egrep"]
    | Fgrep [@name "fgrep"]
    | Rg [@name "rg"]
    | Echo [@name "echo"]
    | Printf [@name "printf"]
    | True [@name "true"]
    | False [@name "false"]
    | Colon [@name ":"]
    | Test [@name "test"]
    | Bracket [@name "["]
    | Double_bracket [@name "[["]
    | Exit [@name "exit"]
    | Return [@name "return"]
    | Cd [@name "cd"]
    | Basename [@name "basename"]
    | Dirname [@name "dirname"]
    | Cut [@name "cut"]
    | Tr [@name "tr"]
    | Diff [@name "diff"]
    | Cmp [@name "cmp"]
    | Jq [@name "jq"]
    | Sleep [@name "sleep"]
    | Read [@name "read"]
    | Shift [@name "shift"]
    | Set [@name "set"]
    | Export [@name "export"]
    | Unset [@name "unset"]
    | Mdfind [@name "mdfind"]
    | Gh [@name "gh"]
    | Mktemp [@name "mktemp"]
    | Rm [@name "rm"]
    | Rmdir [@name "rmdir"]
    | Unlink [@name "unlink"]
    | Touch [@name "touch"]
    | Mkdir [@name "mkdir"]
    | Tee [@name "tee"]
    | Cp [@name "cp"]
    | Mv [@name "mv"]
    | Ln [@name "ln"]
    | Install [@name "install"]
    | Git [@name "git"]
    | Sqlite3 [@name "sqlite3"]
  [@@deriving of_json] [@@compact_variants]
end

(** A word the shell reserves: the ones that only group commands, and the statements this reading leaves unread. *)
module Keyword = struct
  type t =
    | If [@name "if"]
    | Then [@name "then"]
    | Elif [@name "elif"]
    | Else [@name "else"]
    | Fi [@name "fi"]
    | While [@name "while"]
    | Until [@name "until"]
    | Do [@name "do"]
    | Done [@name "done"]
    | Not [@name "!"]
    | Opening_brace [@name "{"]
    | Closing_brace [@name "}"]
    | For [@name "for"]
    | Case [@name "case"]
    | Select [@name "select"]
    | Function [@name "function"]
  [@@deriving json] [@@compact_variants]
end

let rec of_script script =
  let exception Unread of string in
  let literal word = match word.parts with [] -> Some "" | [ Text text ] -> Some text | _ -> None in
  let rendered word = String.concat "" (List.map (function Text text -> text | Var name -> "$" ^ name | Sub inner -> "$(" ^ inner ^ ")") word.parts) in
  let empty = { assigns = []; words = []; redirects = [] } in
  let plain name = match name <> "" && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) name with true -> Some name | false -> None in
  let items text =
  let n = String.length text in
  let bodies = Hashtbl.create 2 and pending = ref [] and count = ref 0 in
  let rec matching at depth =
    match at < n with
    | false -> raise (Unread "an unclosed $(")
    | true -> (
        match text.[at] with
        | ')' when depth = 0 -> at
        | ')' -> matching (at + 1) (depth - 1)
        | '(' -> matching (at + 1) (depth + 1)
        | '\'' -> (match String.index_from_opt text (at + 1) '\'' with Some close -> matching (close + 1) depth | None -> raise (Unread "an unterminated quote"))
        | '"' ->
            let rec closing at = match at < n with false -> raise (Unread "an unterminated quote") | true -> (match text.[at] with '"' -> at | '\\' -> closing (at + 2) | _ -> closing (at + 1)) in
            matching (closing (at + 1) + 1) depth
        | '\\' -> matching (at + 2) depth
        | _ -> matching (at + 1) depth)
  in
  let rec named at = match at < n with true -> (match text.[at] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> named (at + 1) | _ -> at) | false -> at in
  let dollar at =
    match at < n with
    | false -> (Text "$", at)
    | true -> (
        match text.[at] with
        | '(' when at + 1 < n && text.[at + 1] = '(' -> raise (Unread "arithmetic $((…))")
        | '(' ->
            let close = matching (at + 1) 0 in
            (Sub (String.sub text (at + 1) (close - at - 1)), close + 1)
        | '{' -> (
            match String.index_from_opt text at '}' with
            | Some close when close > at + 1 && named (at + 1) = close -> (Var (String.sub text (at + 1) (close - at - 1)), close + 1)
            | Some _ | None -> raise (Unread "an expansion ${…} with an operator"))
        | 'A' .. 'Z' | 'a' .. 'z' | '_' ->
            let stop = named at in
            (Var (String.sub text at (stop - at)), stop)
        | ('?' | '#' | '$' | '!' | '@' | '*' | '-' | '0' .. '9') as special -> (Var (String.make 1 special), at + 1)
        | _ -> (Text "$", at))
  in
  let word at =
    let rec double at parts =
      match at < n with
      | false -> raise (Unread "an unterminated quote")
      | true -> (
          match text.[at] with
          | '"' -> (parts, at + 1)
          | '`' -> raise (Unread "backquotes")
          | '\\' when at + 1 < n && List.mem text.[at + 1] [ '$'; '`'; '"'; '\\' ] -> double (at + 2) (Text (String.make 1 text.[at + 1]) :: parts)
          | '\\' when at + 1 < n && text.[at + 1] = '\n' -> double (at + 2) parts
          | '$' ->
              let part, next = dollar (at + 1) in
              double next (part :: parts)
          | c -> double (at + 1) (Text (String.make 1 c) :: parts))
    in
    let rec go at parts quoting =
      match at < n with
      | false -> (parts, quoting, at)
      | true -> (
          match text.[at] with
          | ' ' | '\t' | '\n' | ';' | '&' | '|' | '<' | '>' | '(' | ')' -> (parts, quoting, at)
          | '\'' -> (
              match String.index_from_opt text (at + 1) '\'' with
              | Some close -> go (close + 1) (Text (String.sub text (at + 1) (close - at - 1)) :: parts) Quoted
              | None -> raise (Unread "an unterminated quote"))
          | '"' ->
              let parts, next = double (at + 1) parts in
              go next parts Quoted
          | '`' -> raise (Unread "backquotes")
          | '\\' when at + 1 < n && text.[at + 1] = '\n' -> go (at + 2) parts quoting
          | '\\' when at + 1 < n -> go (at + 2) (Text (String.make 1 text.[at + 1]) :: parts) Quoted
          | '\\' -> go (at + 1) parts quoting
          | '$' ->
              let part, next = dollar (at + 1) in
              go next (part :: parts) quoting
          | c -> go (at + 1) (Text (String.make 1 c) :: parts) quoting)
    in
    let parts, quoting, next = go at [] Bare in
    let merged =
      List.fold_left
        (fun merged part -> match (part, merged) with Text more, Text text :: rest -> Text (text ^ more) :: rest | _ -> part :: merged)
        [] (List.rev parts)
    in
    ({ parts = List.rev merged; quoting }, next)
  in
  let bodies_from at =
    let rec lines at delimiter taken =
      match at < n with
      | false -> raise (Unread "a here-document without its end")
      | true ->
          let stop = Option.value ~default:n (String.index_from_opt text at '\n') in
          let line = String.sub text at (stop - at) in
          if line = delimiter then (List.rev taken, stop + 1) else lines (stop + 1) delimiter (line :: taken)
    in
    let next =
      List.fold_left
        (fun at (index, delimiter) ->
          let body, next = lines at delimiter [] in
          Hashtbl.replace bodies index body;
          next)
        at (List.rev !pending)
    in
    pending := [];
    next
  in
  let rec lex at tokens =
    match at < n with
    | false -> (
        match !pending with [] -> List.rev tokens | _ :: _ -> raise (Unread "a here-document without its end"))
    | true -> (
        let next = if at + 1 < n then Some text.[at + 1] else None in
        match (text.[at], next) with
        | (' ' | '\t'), _ -> lex (at + 1) tokens
        | '\\', Some '\n' -> lex (at + 2) tokens
        | '#', _ -> lex (Option.value ~default:n (String.index_from_opt text at '\n')) tokens
        | '\n', _ -> lex (bodies_from (at + 1)) (Joint Seq :: tokens)
        | ';', Some ';' -> raise (Unread "a case statement")
        | ';', _ -> lex (at + 1) (Joint Seq :: tokens)
        | '&', Some '&' -> lex (at + 2) (Joint And :: tokens)
        | '&', Some '>' -> raise (Unread "&>")
        | '&', _ -> lex (at + 1) (Joint Seq :: tokens)
        | '|', Some '|' -> lex (at + 2) (Joint Or :: tokens)
        | '|', Some '&' -> raise (Unread "|&")
        | '|', _ -> lex (at + 1) (Joint Pipe :: tokens)
        | ('(' | ')'), _ -> raise (Unread "a subshell")
        | ('<' | '>'), _ -> redirect at tokens
        | '0' .. '9', _ when (let stop = named at in stop < n && (text.[stop] = '<' || text.[stop] = '>') && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub text at (stop - at))) ->
            redirect (named at) tokens
        | _ ->
            let read, after = word at in
            lex after (Word read :: tokens))
  and redirect at tokens =
    let starts prefix = at + String.length prefix <= n && String.sub text at (String.length prefix) = prefix in
    match List.find_opt starts [ "<<<"; "<<-"; "<<"; ">>"; ">|"; "<>"; ">&"; "<&"; ">"; "<" ] with
    | Some "<<<" -> raise (Unread "a here-string")
    | Some "<<-" -> raise (Unread "a tab-stripping here-document")
    | Some "<<" ->
        let rec blank at = match at < n && (text.[at] = ' ' || text.[at] = '\t') with true -> blank (at + 1) | false -> at in
        let delimiter, after = word (blank (at + 2)) in
        let tag = String.concat "" (List.map (function Text text -> text | Var _ | Sub _ -> "$") delimiter.parts) in
        let tag =
          match (delimiter.quoting, plain tag) with
          | _, None -> raise (Unread "a here-document whose end is not a plain word")
          | Bare, Some _ -> raise (Unread "an unquoted here-document, whose body expands")
          | Quoted, Some tag -> tag
        in
        incr count;
        pending := (!count, tag) :: !pending;
        lex after (Body !count :: tokens)
    | Some ((">>" | ">|" | "<>" | ">") as op) -> lex (at + String.length op) (Out :: tokens)
    | Some ((">&" | "<&") as op) -> lex (at + String.length op) (Dups :: tokens)
    | Some _ -> lex (at + 1) (In :: tokens)
    | None -> lex (at + 1) tokens
  in
  let rec parse tokens joint current items =
    let kept = match current = empty with true -> items | false -> (joint, current) :: items in
    match tokens with
    | [] -> List.rev kept
    | Joint next :: rest -> parse rest (match current = empty with true -> (match joint with Seq -> next | _ -> joint) | false -> next) empty kept
    | (Out | In | Dups) :: Word target :: rest ->
        let redirect = match List.hd tokens with Out -> Into target | In -> From target | _ -> Dup in
        parse rest joint { current with redirects = current.redirects @ [ redirect ] } items
    | (Out | In | Dups) :: _ -> raise (Unread "a redirect without a target")
    | Body index :: rest -> parse rest joint { current with redirects = current.redirects @ [ Here (Option.value ~default:[] (Hashtbl.find_opt bodies index)) ] } items
    | Word word :: rest -> (
        let assignment =
          match (current.words, word.parts) with
          | [], Text text :: more -> (
              match String.index_opt text '=' with
              | Some at ->
                  let value = String.sub text (at + 1) (String.length text - at - 1) in
                  Option.map (fun name -> (name, { word with parts = (match value with "" -> more | _ -> Text value :: more) })) (plain (String.sub text 0 at))
              | None -> None)
          | _ -> None
        in
        match (assignment, current.words, Option.bind (literal word) (Derived.Word.read Keyword.of_json)) with
        | Some assigned, _, _ -> parse rest joint { current with assigns = current.assigns @ [ assigned ] } items
        | None, [], Some (If | Then | Elif | Else | Fi | While | Until | Do | Done | Not | Opening_brace | Closing_brace) -> parse rest joint current items
        | None, [], Some ((For | Case | Select | Function) as keyword) -> raise (Unread ("a " ^ Derived.Word.said Keyword.to_json keyword ^ " statement"))
        | None, _, _ -> parse rest joint { current with words = current.words @ [ word ] } items)
  in
  parse (lex 0 []) Seq empty []
  in
  let subs words = List.concat_map (fun word -> List.filter_map (function Sub inner -> Some inner | Text _ | Var _ -> None) word.parts) words in
  let rec first = function [] -> Reads | Changes change :: _ -> Changes change | Reads :: rest -> first rest in
  let scratched scratch word =
    match word.parts with
    | Var name :: rest when List.mem name scratch -> (
        match List.map (function Text text -> Some text | Var _ | Sub _ -> None) rest with
        | [] -> `Scratch
        | [ Some tail ] when String.length tail > 1 && tail.[0] = '/' && not (List.mem ".." (String.split_on_char '/' tail)) -> `Scratch
        | _ -> `Elsewhere)
    | _ -> `Elsewhere
  in
  let query line =
    let squeezed = String.concat "" (String.split_on_char ' ' (String.lowercase_ascii (String.concat "" (String.split_on_char '\t' line)))) in
    let holds needle =
      let size = String.length needle in
      let rec from at = at + size <= String.length squeezed && (String.sub squeezed at size = needle || from (at + 1)) in
      from 0
    in
    match String.split_on_char ' ' (String.trim line) with
    | dot :: _ when String.starts_with ~prefix:"." dot -> List.mem dot [ ".tables"; ".schema"; ".indexes"; ".databases" ]
    | _ -> not (List.exists holds [ "writefile("; "edit("; "load_extension("; "fts3_tokenizer("; "vacuum" ])
  in
  let rec run scratch ~stdin name args =
    let paths = List.filter (fun arg -> not (String.starts_with ~prefix:"-" (rendered arg))) args in
    let all_scratch change = Option.fold ~none:Reads ~some:(fun arg -> Changes (change (rendered arg))) (List.find_opt (fun arg -> scratched scratch arg = `Elsewhere) paths) in
    match Derived.Word.read Program.of_json name with
    | Some
        ( Ls | Cat | Head | Tail | Wc | Pwd | Which | File | Stat | Du | Df | Grep | Egrep | Fgrep | Rg | Echo | Printf | True | False | Colon | Test | Bracket
        | Double_bracket | Exit | Return | Cd | Basename | Dirname | Cut | Tr | Diff | Cmp | Jq | Sleep | Read | Shift | Set | Export | Unset | Mdfind ) ->
        Reads
    | Some Gh -> (
        match List.map literal args with
        | Some "repo" :: Some ("list" | "view") :: rest | Some "search" :: Some ("repos" | "code") :: rest
          when List.for_all (function Some word -> word <> "--web" && word <> "-w" | None -> true) rest ->
            Reads
        | _ -> Changes (Runs name))
    | Some Mktemp ->
        let rec flags = function
          | [] -> Reads
          | ("-d" | "-q" | "-u") :: more -> flags more
          | "-t" :: _ :: more -> flags more
          | other :: _ -> Changes (Temp_outside other)
        in
        flags (List.map rendered args)
    | Some (Rm | Rmdir | Unlink) -> all_scratch (fun path -> Removes path)
    | Some (Touch | Mkdir | Tee) -> all_scratch (fun path -> Writes_into path)
    | Some (Cp | Mv | Ln | Install) -> (
        match List.rev paths with last :: _ when scratched scratch last = `Scratch -> Reads | last :: _ -> Changes (Moves (rendered last)) | [] -> Changes (Moves name))
    | Some Git -> (
        match List.map literal args with
        | Some "--no-pager" :: Some sub :: rest | Some sub :: rest ->
            (match List.mem sub [ "status"; "log"; "diff"; "show"; "rev-parse"; "ls-files"; "blame"; "grep"; "describe"; "shortlog"; "cat-file" ] && List.for_all (function Some word -> not (String.starts_with ~prefix:"--output" word || word = "-o") | None -> true) rest with
            | true -> Reads
            | false -> Changes (Git_writes sub))
        | _ -> Changes (Git_writes ""))
    | Some Sqlite3 -> (
        match (List.filter_map literal args, stdin) with
        | literals, Some fed when List.length literals = List.length args -> (
            let rec split flags texts = function
              | [] -> (flags, List.rev texts)
              | ("-separator" | "-newline" | "-nullvalue") as flag :: _ :: more -> split (flag :: flags) texts more
              | word :: more when String.starts_with ~prefix:"-" word -> split (word :: flags) texts more
              | word :: more -> split flags (word :: texts) more
            in
            match split [] [] literals with
            | flags, _ :: queries
              when List.mem "-readonly" flags
                   && List.for_all
                        (fun flag ->
                          List.mem flag
                            [ "-readonly"; "-header"; "-noheader"; "-json"; "-csv"; "-column"; "-line"; "-list"; "-box"; "-table"; "-markdown"; "-batch"; "-bail"; "-tabs"; "-quote"; "-separator"; "-newline"; "-nullvalue" ])
                        flags
                   && List.for_all query (queries @ fed) ->
                Reads
            | _ -> Changes Sqlite_unchecked)
        | _ -> Changes Sqlite_unchecked)
    | None when String.contains name '/' -> (
        match (Filename.dirname name, Filename.basename name) with
        | ("/bin" | "/usr/bin" | "/usr/local/bin" | "/opt/homebrew/bin"), program when not (String.contains program '/') && program <> "" -> (
            match run scratch ~stdin program args with Changes (Runs _) -> Changes (Runs name) | other -> other)
        | _ -> Changes (Runs name))
    | None -> Changes (Runs name)
  and command scratch joint command =
    let inner = List.map of_script (subs (List.map snd command.assigns @ command.words @ List.filter_map (function Into word | From word -> Some word | Dup | Here _ -> None) command.redirects)) in
    let redirected =
      List.map
        (function
          | Into word when scratched scratch word = `Scratch || List.mem (literal word) [ Some "/dev/null"; Some "/dev/stdout"; Some "/dev/stderr"; Some "/dev/tty" ] -> Reads
          | Into word -> Changes (Writes_into (rendered word))
          | From _ | Dup | Here _ -> Reads)
        command.redirects
    in
    let stdin =
      match (joint, List.rev command.redirects) with
      | Pipe, _ -> None
      | _, redirects -> (
          match List.find_opt (function From _ | Here _ -> true | Into _ | Dup -> false) redirects with
          | Some (Here lines) -> Some lines
          | Some (From _ | Into _ | Dup) -> None
          | None -> Some [])
    in
    first
      (inner @ redirected
      @
      match command.words with
      | [] -> []
      | name :: args -> [ Option.fold ~none:(Changes (Unfollowed ("a command named by " ^ rendered name))) ~some:(fun name -> run scratch ~stdin name args) (literal name) ])
  in
  let rec classified scratch = function
    | [] -> Reads
    | (joint, current) :: rest -> (
        match command scratch joint current with
        | Changes change -> Changes change
        | Reads ->
            let guard = match rest with (Or, { words = guard :: _; _ }) :: _ when List.mem (literal guard) [ Some "exit"; Some "return" ] -> `Guarded | _ -> `Unguarded in
            let made value =
              match (value.parts, guard) with
              | [ Sub inner ], `Guarded -> (
                  match items inner with
                  | [ (_, { words = made :: flags; assigns = []; redirects = [] }) ]
                    when literal made = Some "mktemp" && List.for_all (fun flag -> List.mem (literal flag) [ Some "-d"; Some "-q" ]) flags ->
                      `Temp
                  | _ | (exception Unread _) -> `Plain)
              | _ -> `Plain
            in
            classified
              (List.fold_left
                 (fun scratch (name, value) -> match made value with `Temp -> name :: scratch | `Plain -> List.filter (fun known -> known <> name) scratch)
                 scratch current.assigns)
              rest)
  in
  match classified [] (items script) with
  | reach -> reach
  | exception Unread why -> Changes (Unfollowed why)

let said = function
  | Writes_into path -> "it writes " ^ path
  | Removes path -> "it removes " ^ path
  | Moves path -> "it copies or moves files onto " ^ path
  | Temp_outside template -> "it makes a temp file from " ^ template ^ ", outside the temp folder"
  | Git_writes "" -> "it runs git without a subcommand TeaIDE knows reads"
  | Git_writes sub -> "it runs git " ^ sub ^ ", which writes"
  | Sqlite_unchecked -> "it runs sqlite3 in a way that may write"
  | Runs program -> "it runs " ^ program ^ ", which TeaIDE does not know only reads"
  | Unfollowed why -> "it holds " ^ why ^ ", which TeaIDE does not read"
