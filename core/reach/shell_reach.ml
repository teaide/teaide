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

module Secret = struct
  type t =
    | Ssh [@name ".ssh"]
    | Gnupg [@name ".gnupg"]
    | Aws [@name ".aws"]
    | Azure [@name ".azure"]
    | Gcloud [@name ".config/gcloud"]
    | Kube [@name ".kube"]
    | Docker [@name ".docker"]
    | Gh [@name ".config/gh"]
    | Hub [@name ".config/hub"]
    | One_password [@name ".config/op"]
    | Netrc [@name ".netrc"]
    | Npmrc [@name ".npmrc"]
    | Pypirc [@name ".pypirc"]
    | Git_credentials [@name ".git-credentials"]
    | Cargo_credentials [@name ".cargo/credentials"]
    | Cargo_credentials_toml [@name ".cargo/credentials.toml"]
    | Gem_credentials [@name ".gem/credentials"]
    | Vault_token [@name ".vault-token"]
    | Terraform_credentials [@name ".terraform.d/credentials.tfrc.json"]
    | Password_store [@name ".password-store"]
    | Teagent [@name ".teagent"]
    | Claude [@name ".claude"]
    | Claude_state [@name ".claude.json"]
    | Codex [@name ".codex"]
    | Teaide_config [@name ".config/teaide"]
    | Teaide_state [@name ".teaide"]
    | Bash_history [@name ".bash_history"]
    | Zsh_history [@name ".zsh_history"]
    | Python_history [@name ".python_history"]
    | Keychains [@name "Library/Keychains"]
    | Keyrings [@name ".local/share/keyrings"]
    | Chrome [@name "Library/Application Support/Google/Chrome"]
    | Firefox [@name "Library/Application Support/Firefox"]
    | Brave [@name "Library/Application Support/BraveSoftware"]
    | Edge [@name "Library/Application Support/Microsoft Edge"]
    | Arc [@name "Library/Application Support/Arc"]
    | Safari [@name "Library/Safari"]
    | Cookies [@name "Library/Cookies"]
    | Mail [@name "Library/Mail"]
    | Messages [@name "Library/Messages"]
    | Firefox_linux [@name ".mozilla"]
    | Chrome_linux [@name ".config/google-chrome"]
    | Chromium_linux [@name ".config/chromium"]
    | Brave_linux [@name ".config/BraveSoftware"]
    | Processes [@name "/proc"]
    | Dotenv [@name ".env"]
  [@@deriving to_json, enumerate] [@@compact_variants]

  let path secret = Derived.Word.said to_json secret
end

type private_read =
  | Secret of { secret : Secret.t; path : string }
  | Around_secret of { secret : Secret.t; folder : string }
  | Environment
  | Personal of string
  | Unplaced of string

type exposure = Shareable | Private of private_read
type ground = { home : string; projects : string list }

(** A variable the login sets, which tells where and who, never a key. *)
module Login = struct
  type t =
    | Home [@name "HOME"]
    | Pwd [@name "PWD"]
    | Oldpwd [@name "OLDPWD"]
    | User [@name "USER"]
    | Logname [@name "LOGNAME"]
    | Shell [@name "SHELL"]
    | Path [@name "PATH"]
    | Tmpdir [@name "TMPDIR"]
    | Lang [@name "LANG"]
    | Term [@name "TERM"]
  [@@deriving of_json] [@@compact_variants]
end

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
    | Uname [@name "uname"]
    | Whoami [@name "whoami"]
    | Arch [@name "arch"]
    | Sw_vers [@name "sw_vers"]
    | Date [@name "date"]
    | Env [@name "env"]
    | Printenv [@name "printenv"]
    | Opam [@name "opam"]
  [@@deriving of_json, to_json] [@@compact_variants]
end

(** The only argument that makes any program tell its version and stop. *)
module Flag = struct
  type t = Version [@name "--version"] [@@deriving of_json] [@@compact_variants]
end

(** An opam subcommand, or the word after [opam switch], that only reads. *)
module Opam_read = struct
  type t = Switch [@name "switch"] | List [@name "list"] | Show [@name "show"] [@@deriving of_json] [@@compact_variants]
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
    | Within [@name "in"]
    | Case [@name "case"]
    | Select [@name "select"]
    | Function [@name "function"]
  [@@deriving json] [@@compact_variants]
end

exception Unread of string

let literal word = match word.parts with [] -> Some "" | [ Text text ] -> Some text | _ -> None
let rendered word = String.concat "" (List.map (function Text text -> text | Var name -> "$" ^ name | Sub inner -> "$(" ^ inner ^ ")") word.parts)

let items text =
  let empty = { assigns = []; words = []; redirects = [] } in
  let plain name = match name <> "" && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) name with true -> Some name | false -> None in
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
  let keyword = function Word word -> Option.bind (literal word) (Derived.Word.read Keyword.of_json) | Joint _ | Out | In | Dups | Body _ -> None in
  let starts_next starting token =
    match (token, keyword token) with
    | Joint _, _ -> `Starting
    | Word _, Some (If | Then | Elif | Else | While | Until | Do | Done | Not | Opening_brace | Closing_brace) when starting = `Starting -> `Starting
    | (Word _ | Out | In | Dups | Body _), _ -> `Within
  in
  let widest = 64 in
  let rec unrolled starting = function
    | [] -> []
    | (Word _ as token) :: rest when starting = `Starting && keyword token = Some For -> (
        let name, after =
          match rest with
          | Word name :: Word within :: after when keyword (Word within) = Some Within -> (
              match Option.bind (literal name) plain with Some name -> (name, after) | None -> raise (Unread "a for statement"))
          | _ -> raise (Unread "a for statement over the script's arguments")
        in
        let rec listed taken = function
          | Word value :: more -> listed (value :: taken) more
          | Joint Seq :: more -> (List.rev taken, more)
          | _ -> raise (Unread "a for statement")
        in
        let values, after = listed [] after in
        let rec opened = function Joint Seq :: more -> opened more | token :: more when keyword token = Some Do -> more | _ -> raise (Unread "a for statement without do") in
        let rec body taken starting depth = function
          | [] -> raise (Unread "a for statement without done")
          | token :: more -> (
              match (starting, keyword token, depth) with
              | `Starting, Some Done, 0 -> (List.rev taken, more)
              | `Starting, Some Done, _ -> body (token :: taken) (starts_next starting token) (depth - 1) more
              | `Starting, Some Do, _ -> body (token :: taken) (starts_next starting token) (depth + 1) more
              | (`Starting | `Within), _, _ -> body (token :: taken) (starts_next starting token) depth more)
        in
        let inside, rest = body [] `Starting 0 (opened after) in
        let given (value : word) = function
          | Word word ->
              let parts = List.concat_map (function Var var when String.equal var name -> value.parts | part -> [ part ]) word.parts in
              let merged = List.fold_left (fun merged part -> match (part, merged) with Text more, Text text :: kept -> Text (text ^ more) :: kept | _ -> part :: merged) [] parts in
              Word { word with parts = List.rev merged }
          | (Joint _ | Out | In | Dups | Body _) as token -> token
        in
        match List.compare_length_with values widest > 0 with
        | true -> raise (Unread "a for statement over too many words")
        | false ->
            let listing = Word { parts = [ Text (Derived.Word.said Program.to_json Colon) ]; quoting = Bare } :: List.map (fun value -> Word value) values @ [ Joint Seq ] in
            unrolled `Starting (listing @ List.concat_map (fun value -> List.map (given value) inside @ [ Joint Seq ]) values @ rest))
    | token :: rest -> token :: unrolled (starts_next starting token) rest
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
        | None, [], Some ((For | Within | Case | Select | Function) as keyword) -> raise (Unread ("a " ^ Derived.Word.said Keyword.to_json keyword ^ " statement"))
        | None, _, _ -> parse rest joint { current with words = current.words @ [ word ] } items)
  in
  parse (unrolled `Starting (lex 0 [])) Seq empty []

let subs words = List.concat_map (fun word -> List.filter_map (function Sub inner -> Some inner | Text _ | Var _ -> None) word.parts) words

let rec of_script script =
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
        | Double_bracket | Exit | Return | Cd | Basename | Dirname | Cut | Tr | Diff | Cmp | Jq | Sleep | Read | Shift | Set | Export | Unset | Mdfind | Uname
        | Whoami | Arch | Sw_vers | Printenv ) ->
        Reads
    | Some Env -> (match args with [] -> Reads | _ :: _ -> Changes (Runs name))
    | Some Opam -> (
        match List.map (fun arg -> Option.bind (literal arg) (Derived.Word.read Opam_read.of_json)) args with
        | Some Switch :: Some (List | Show) :: _ | Some (List | Show) :: _ -> Reads
        | _ -> Changes (Runs name))
    | Some Date -> (
        match List.for_all (fun arg -> match String.to_seq (rendered arg) () with Seq.Cons ('+', _) -> true | Seq.Cons _ | Seq.Nil -> List.mem (rendered arg) [ "-u"; "-R"; "--utc" ]) args with
        | true -> Reads
        | false -> Changes (Runs name))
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
      | _ :: [ flag ] when Option.bind (literal flag) (Derived.Word.read Flag.of_json) = Some Flag.Version -> [ Reads ]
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

type reading =
  | Script of string
  | Contents of string
  | Names of string
  | Tree of string
  | Mention of string
  | Contained of { folder : string; script : string }

let exposure ground reading =
  let real path = match Unix.realpath path with found -> Some found | exception Unix.Unix_error _ -> None in
  let homes = List.sort_uniq String.compare (ground.home :: Option.to_list (real ground.home)) in
  let projects = List.sort_uniq String.compare (ground.projects @ List.filter_map real ground.projects) in
  let under root path = String.equal path root || String.starts_with ~prefix:(Filename.concat root "") path in
  let names path = List.filter (fun name -> String.length name > 0 && not (String.equal name Filename.current_dir_name)) (String.split_on_char '/' path) in
  let shown path =
    Option.fold ~none:path
      ~some:(fun home -> "~" ^ String.sub path (String.length home) (String.length path - String.length home))
      (List.find_opt (fun home -> under home path) homes)
  in
  let secret_of path =
    let normal =
      List.rev
        (List.fold_left
           (fun kept name -> match (String.equal name Filename.parent_dir_name, kept) with true, _ :: up -> up | true, [] -> [] | false, _ -> name :: kept)
           [] (names path))
    in
    let lexical = Filename.concat "/" (String.concat "/" normal) in
    Option.map
      (fun secret -> Secret { secret; path = shown lexical })
      (List.find_opt
         (fun (secret : Secret.t) ->
           match secret with
           | Dotenv -> List.exists (String.starts_with ~prefix:(Secret.path Dotenv)) (Option.to_list (List.nth_opt (List.rev normal) 0))
           | Processes -> under (Secret.path Processes) lexical
           | _ -> List.exists (fun home -> under (Filename.concat home (Secret.path secret)) lexical) homes)
         Secret.all)
  in
  let own = match reading with Contained { folder; _ } -> List.sort_uniq String.compare (folder :: Option.to_list (real folder)) | Script _ | Contents _ | Names _ | Tree _ | Mention _ -> [] in
  let held depth path =
    match (Option.bind (real path) (fun found -> List.find_opt (fun folder -> under folder found) own), secret_of path) with
    | Some _, _ -> None
    | None, Some secret -> Some secret
    | None, None ->
        Option.bind (real path) (fun found ->
            let rec checkout folder =
              match (List.exists (String.equal folder) homes, String.equal (Filename.dirname folder) folder) with
              | true, _ | _, true -> false
              | false, false -> Sys.file_exists (Filename.concat folder ".git") || checkout (Filename.dirname folder)
            in
            let holding =
              match depth with
              | `Shallow -> None
              | `Deep ->
                  List.find_map
                    (fun (secret : Secret.t) ->
                      match secret with
                      | Dotenv -> None
                      | Processes -> Option.map (fun _ -> Around_secret { secret; folder = shown found }) (List.find_opt (under found) [ Secret.path Processes ])
                      | _ -> Option.map (fun _ -> Around_secret { secret; folder = shown found }) (List.find_opt (fun home -> under found (Filename.concat home (Secret.path secret))) homes))
                    Secret.all
            in
            match (secret_of found, holding) with
            | Some secret, _ | None, Some secret -> Some secret
            | None, None when List.exists (fun project -> under project found) projects -> None
            | None, None when (match depth with `Deep -> List.exists (under found) homes | `Shallow -> false) -> Some (Personal (shown found))
            | None, None when List.exists (fun home -> under home found) homes && not (checkout found) -> Some (Personal (shown found))
            | None, None -> None)
  in
  let globbed name = String.exists (function '*' | '?' | '[' -> true | _ -> false) name in
  let fits pattern name =
    let size = String.length pattern and length = String.length name in
    let rec from at taken =
      match at < size with
      | false -> taken = length
      | true -> (
          match pattern.[at] with
          | '*' -> from (at + 1) taken || (taken < length && from at (taken + 1))
          | '?' -> taken < length && from (at + 1) (taken + 1)
          | '[' -> taken < length && from (Option.value ~default:(size - 1) (String.index_from_opt pattern (at + 1) ']') + 1) (taken + 1)
          | c -> taken < length && name.[taken] = c && from (at + 1) (taken + 1))
    in
    (length = 0 || name.[0] <> '.' || (size > 0 && pattern.[0] = '.')) && from 0 0
  in
  let reached depth path =
    match List.exists globbed (names path) with
    | false -> Option.to_list (held depth path)
    | true -> (
        let exception Too_wide in
        let widest = 4096 in
        match
          List.fold_left
            (fun folders name ->
              match globbed name with
              | false -> List.map (fun folder -> Filename.concat folder name) folders
              | true ->
                  let matched =
                    List.concat_map
                      (fun folder ->
                        match Sys.readdir folder with
                        | entries -> List.filter_map (fun entry -> match fits name entry with true -> Some (Filename.concat folder entry) | false -> None) (Array.to_list entries)
                        | exception Sys_error _ -> [])
                      folders
                  in
                  match List.compare_length_with matched widest > 0 with true -> raise Too_wide | false -> matched)
            [ "/" ] (names path)
        with
        | matches -> List.filter_map (held depth) matches
        | exception Too_wide -> [ Unplaced path ])
  in
  let contains needle text =
    let size = String.length needle in
    List.exists (fun at -> String.equal (String.sub text at size) needle) (List.init (max 0 (String.length text - size + 1)) Fun.id)
  in
  let rec reads ~cwd ~set ~scratch script =
    let spot ~cwd ~scratch word =
      let texts parts = List.fold_right (fun part rest -> match (part, rest) with Text text, Some rest -> Some (text ^ rest) | (Text _ | Var _ | Sub _), _ -> None) parts (Some "") in
      let at folder rest = Option.fold ~none:`Unplaced ~some:(fun rest -> `Path (folder ^ rest)) (texts rest) in
      match word.parts with
      | Var name :: rest when List.mem name scratch ->
          Option.fold ~none:`Unplaced
            ~some:(fun tail -> match List.mem Filename.parent_dir_name (String.split_on_char '/' tail) with true -> `Unplaced | false -> `Scratch)
            (texts rest)
      | Var name :: rest -> (
          match Derived.Word.read Login.of_json name with
          | Some Home -> at ground.home rest
          | Some Pwd -> Option.fold ~none:`Unplaced ~some:(fun cwd -> at cwd rest) cwd
          | Some (Oldpwd | User | Logname | Shell | Path | Tmpdir | Lang | Term) | None -> `Unplaced)
      | parts ->
          Option.fold ~none:`Unplaced
            ~some:(fun text ->
              match String.to_seq text () with
              | Seq.Cons ('~', after) -> (
                  match after () with Seq.Nil | Seq.Cons ('/', _) -> `Path (ground.home ^ String.sub text 1 (String.length text - 1)) | Seq.Cons _ -> `Unplaced)
              | Seq.Cons ('/', _) -> `Path text
              | Seq.Cons _ | Seq.Nil -> Option.fold ~none:`Unplaced ~some:(fun cwd -> `Path (Filename.concat cwd text)) cwd)
            (texts parts)
    in
    let located ~depth ~cwd ~scratch word = match spot ~cwd ~scratch word with `Path path -> reached depth path | `Scratch -> [] | `Unplaced -> [ Unplaced (rendered word) ] in
    let flagged word = match String.to_seq (rendered word) () with Seq.Cons ('-', _) -> true | Seq.Cons _ | Seq.Nil -> false in
    let rec walk ~cwd ~set ~scratch = function
      | [] -> []
      | (_, (command : command)) :: rest ->
          let words = List.map snd command.assigns @ command.words @ List.filter_map (function Into word | From word -> Some word | Dup | Here _ -> None) command.redirects in
          let scratch =
            scratch
            @ List.filter_map
                (fun (name, value) ->
                  match value.parts with
                  | [ Sub inner ] -> (
                      match items inner with
                      | [ (_, { words = made :: _; _ }) ] when Option.bind (literal made) (Derived.Word.read Program.of_json) = Some Program.Mktemp -> Some name
                      | _ | (exception Unread _) -> None)
                  | _ -> None)
                command.assigns
          in
          let inner = List.concat_map (reads ~cwd ~set ~scratch) (subs words) in
          let environment =
            List.filter_map
              (function
                | Var name when not (List.mem name set || List.mem name scratch) -> (
                    match (Derived.Word.read Login.of_json name, String.to_seq name ()) with
                    | Some _, _ -> None
                    | None, Seq.Cons (('A' .. 'Z' | 'a' .. 'z' | '_'), _) -> Some Environment
                    | None, (Seq.Cons _ | Seq.Nil) -> None)
                | Var _ | Text _ | Sub _ -> None)
              (List.concat_map (fun word -> word.parts) words)
          in
          let set = set @ List.map fst command.assigns in
          let fed = List.concat_map (function From word -> located ~depth:`Shallow ~cwd ~scratch word | Into _ | Dup | Here _ -> []) command.redirects in
          let here = List.concat_map (function Here lines -> lines | Into _ | From _ | Dup -> []) command.redirects in
          let program, args =
            match command.words with
            | [] -> (None, [])
            | name :: args ->
                ( Option.bind (literal name) (fun name ->
                      Derived.Word.read Program.of_json
                        (match List.mem (Filename.dirname name) [ "/bin"; "/usr/bin"; "/usr/local/bin"; "/opt/homebrew/bin" ] with true -> Filename.basename name | false -> name)),
                  args )
          in
          let paths = List.filter (fun word -> not (flagged word)) args in
          let attached =
            List.filter_map
              (fun word ->
                let shown = rendered word in
                Option.map
                  (fun at -> { parts = [ Text (String.sub shown at (String.length shown - at)) ]; quoting = word.quoting })
                  (match String.index_opt shown '=' with Some equals -> Some (equals + 1) | None -> String.index_opt shown '/'))
              (List.filter flagged args)
          in
          let folder depth = Option.fold ~none:[ Unplaced "the folder it runs in" ] ~some:(reached depth) cwd in
          let metadata found = List.filter (function Personal _ -> false | Secret _ | Around_secret _ | Environment | Unplaced _ -> true) found in
          let content depth words = List.concat_map (located ~depth ~cwd ~scratch) (words @ attached) in
          let short letters word =
            match String.to_seq (rendered word) () with
            | Seq.Cons ('-', rest) -> (match rest () with Seq.Cons ('-', _) | Seq.Nil -> false | Seq.Cons _ -> String.exists (fun letter -> List.mem letter letters) (rendered word))
            | Seq.Cons _ | Seq.Nil -> false
          in
          let long names word = List.exists (fun name -> String.starts_with ~prefix:name (rendered word)) names in
          let searched =
            match List.exists (fun word -> short [ 'e'; 'f' ] word || long [ "--regexp"; "--file" ] word) args with true -> paths | false -> List.drop 1 paths
          in
          let around =
            match (searched, List.for_all (fun word -> match spot ~cwd ~scratch word with `Path path -> Sys.file_exists path | `Scratch | `Unplaced -> true) searched) with
            | _ :: _, true -> []
            | [], _ | _, false -> folder `Deep
          in
          let found, cwd =
            match program with
            | Some (Ls | Du) -> (metadata (match paths with [] -> folder `Shallow | _ :: _ -> List.concat_map (located ~depth:`Shallow ~cwd ~scratch) paths), cwd)
            | Some (Stat | File | Wc | Test | Bracket | Double_bracket) -> (metadata (List.concat_map (located ~depth:`Shallow ~cwd ~scratch) paths), cwd)
            | Some (Cat | Head | Tail | Diff | Cmp | Cut) -> (content `Shallow paths, cwd)
            | Some (Grep | Egrep | Fgrep) -> (
                match List.exists (fun word -> short [ 'r'; 'R' ] word || long [ "--recursive"; "--dereference-recursive" ] word) args with
                | true -> (content `Deep searched @ around, cwd)
                | false -> (content `Shallow searched, cwd))
            | Some Rg -> (content `Deep searched @ around, cwd)
            | Some Jq -> ((match List.exists (fun word -> contains "env" (String.lowercase_ascii (rendered word))) (List.filteri (fun at _ -> at = 0) paths) with true -> [ Environment ] | false -> []) @ content `Shallow (List.drop 1 paths), cwd)
            | Some Sqlite3 ->
                let queries = String.lowercase_ascii (String.concat " " (List.map rendered (List.drop 1 paths) @ here)) in
                ((match List.exists (fun needle -> contains needle queries) [ "readfile("; "attach" ] with true -> [ Unplaced "a file its query opens" ] | false -> []) @ content `Shallow (List.filteri (fun at _ -> at = 0) paths), cwd)
            | Some Git -> (content `Shallow paths @ folder `Shallow, cwd)
            | Some (Cp | Mv | Ln | Install) -> (content `Shallow (List.filteri (fun at _ -> at < List.length paths - 1) paths), cwd)
            | Some (Env | Printenv) -> ([ Environment ], cwd)
            | Some Set -> ((match args with [] -> [ Environment ] | _ :: _ -> []), cwd)
            | Some Export -> ((match List.for_all flagged args with true -> [ Environment ] | false -> []), cwd)
            | Some Cd -> ([], match paths with [] -> Some ground.home | [ folder ] -> (match spot ~cwd ~scratch folder with `Path path -> real path | `Scratch | `Unplaced -> None) | _ :: _ :: _ -> None)
            | Some
                ( Pwd | Which | Df | Echo | Printf | True | False | Colon | Exit | Return | Basename | Dirname | Tr | Sleep | Read | Shift | Unset | Mdfind | Gh | Mktemp | Rm
                | Rmdir | Unlink | Touch | Mkdir | Tee | Uname | Whoami | Arch | Sw_vers | Date | Opam )
            | None ->
                ([], cwd)
          in
          let set =
            match program with
            | Some (Read | Export) -> set @ List.filter_map (fun word -> Option.bind (literal word) (fun text -> List.nth_opt (String.split_on_char '=' text) 0)) paths
            | Some _ | None -> set
          in
          inner @ environment @ fed @ found @ walk ~cwd ~set ~scratch rest
    in
    match items script with found -> walk ~cwd ~set ~scratch found | exception Unread why -> [ Unplaced why ]
  in
  let path text =
    match String.to_seq text () with
    | Seq.Cons ('~', after) -> (
        match after () with Seq.Nil | Seq.Cons ('/', _) -> Some (ground.home ^ String.sub text 1 (String.length text - 1)) | Seq.Cons _ -> None)
    | Seq.Cons ('/', _) -> Some text
    | Seq.Cons _ -> Some (Filename.concat ground.home text)
    | Seq.Nil -> None
  in
  let at depth text = Option.fold ~none:[ Unplaced text ] ~some:(reached depth) (path text) in
  match
    match reading with
    | Script script -> reads ~cwd:(Some ground.home) ~set:[] ~scratch:[] script
    | Contained { folder; script } -> reads ~cwd:(Some folder) ~set:[] ~scratch:[] script
    | Contents file -> at `Shallow file
    | Names folder -> List.filter (function Personal _ -> false | Secret _ | Around_secret _ | Environment | Unplaced _ -> true) (at `Shallow folder)
    | Tree folder -> at `Deep folder
    | Mention text -> (
        match (String.to_seq text (), reads ~cwd:(Some ground.home) ~set:[] ~scratch:[] text) with
        | Seq.Cons (('~' | '/'), _), _ -> at `Shallow text
        | (Seq.Cons _ | Seq.Nil), said -> List.filter (function Unplaced _ -> false | Secret _ | Around_secret _ | Environment | Personal _ -> true) said)
  with
  | [] -> Shareable
  | first :: _ -> Private first

let told =
  let kept = ", where this computer keeps keys, sign-ins or what you browsed" in
  function
  | Secret { path; _ } -> "it reads " ^ path ^ kept
  | Around_secret { secret; folder } ->
      "it searches all of " ^ folder ^ ", "
      ^ (match secret with Processes | Dotenv -> Secret.path secret | _ -> Filename.concat "~" (Secret.path secret))
      ^ " too" ^ kept
  | Environment -> "it reads your environment variables, which can hold keys"
  | Personal path -> "it reads " ^ path ^ ", which is outside your projects"
  | Unplaced what -> "it reads " ^ what ^ ", which TeaIDE cannot place"

