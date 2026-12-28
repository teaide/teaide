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
  [@@deriving json] [@@compact_variants]
end

(** A piece of a word: text, a variable's value, or what a command substitution prints. *)
type part = Text of string | Var of string | Sub of string

(** Whether any of a word was quoted, which keeps a here-document's body from expanding. *)
type quoting = Bare | Quoted

type word = { parts : part list; quoting : quoting }

(** What joins a command to the one before it; after [Behind] the one before goes on in the background. *)
type joint = Seq | And | Or | Pipe | Behind

(** A part of a compound that may not run, run again, or run in a shell of its own. *)
type part_of = Loop of int | Once of int | Branch of int

(** Whether a command is the first of its part. *)
type standing = Head | Later

(** Where a redirect points: a file written or read, another descriptor, or a here-document's lines. *)
type redirect = Into of word | From of word | Dup | Here of string list

type token = Word of word | Joint of joint | Out | In | Dups | Body of int
type command = {
  assigns : (string * word) list;
  words : word list;
  redirects : redirect list;
  within : part_of list;  (** The parts it is in, the innermost first. *)
  standing : standing;
}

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

(** A variable that makes a program TeaIDE knows run another one, or read or write elsewhere. *)
module Steering = struct
  type t =
    | Home [@name "HOME"]
    | Pwd [@name "PWD"]
    | Settings_home [@name "XDG_CONFIG_HOME"]
    | Path [@name "PATH"]
    | Env [@name "ENV"]
    | Bash_env [@name "BASH_ENV"]
    | Zdotdir [@name "ZDOTDIR"]
    | Ifs [@name "IFS"]
    | Cdpath [@name "CDPATH"]
    | Tmpdir [@name "TMPDIR"]
    | Pager [@name "PAGER"]
    | Editor [@name "EDITOR"]
    | Visual [@name "VISUAL"]
    | Browser [@name "BROWSER"]
  [@@deriving of_json] [@@compact_variants]
end

(** A value that makes a steering variable run nothing: the plain pager, or a switch. *)
module Still = struct
  type t = Unset [@name ""] | Cat [@name "cat"] | Zero [@name "0"] | One [@name "1"] | True [@name "true"] | False [@name "false"] [@@deriving of_json] [@@compact_variants]
end

(** A long option that makes a reading program run or write, and [--pretty], which begins as one of them does. *)
module Long_option = struct
  type t = Pre [@name "--pre"] | Pretty [@name "--pretty"] | Hostname_bin [@name "--hostname-bin"] | Compile [@name "--compile"] | Target [@name "--target"]
  [@@deriving to_json] [@@compact_variants]

  let begins option text = String.starts_with ~prefix:(Derived.Word.said to_json option) text
end

(** The word for the folder a shell stood in before. *)
module Folder_before = struct
  type t = Before [@name "-"] [@@deriving of_json] [@@compact_variants]
end

exception Unread of string

let literal word = match word.parts with [] -> Some "" | [ Text text ] -> Some text | _ -> None
let rendered word = String.concat "" (List.map (function Text text -> text | Var name -> "$" ^ name | Sub inner -> "$(" ^ inner ^ ")") word.parts)

let rec items text =
  let empty = { assigns = []; words = []; redirects = []; within = []; standing = Later } in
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
          | '$' when at + 1 < n && List.mem text.[at + 1] [ '\''; '"' ] -> raise (Unread "a $'…' string")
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
  let braced raw =
    let size = String.length raw in
    let rec past at =
      match raw.[at] with
      | '\\' -> at + 2
      | '\'' -> Option.fold ~none:size ~some:succ (String.index_from_opt raw (at + 1) '\'')
      | '"' ->
          let rec closing at = if at >= size then size else match raw.[at] with '"' -> at + 1 | '\\' -> closing (at + 2) | _ -> closing (at + 1) in
          closing (at + 1)
      | '$' when at + 1 < size && raw.[at + 1] = '(' ->
          let rec closing at depth = if at >= size then size else match raw.[at] with '(' -> closing (at + 1) (depth + 1) | ')' when depth = 1 -> at + 1 | ')' -> closing (at + 1) (depth - 1) | _ -> closing (past at) depth in
          closing (at + 1) 0
      | '$' when at + 1 < size && raw.[at + 1] = '{' -> Option.fold ~none:size ~some:succ (String.index_from_opt raw at '}')
      | _ -> at + 1
    in
    let rec closed at depth commas =
      if at >= size then None
      else
        match raw.[at] with
        | '{' -> closed (at + 1) (depth + 1) commas
        | '}' when depth = 0 -> Some (at, List.rev commas)
        | '}' -> closed (at + 1) (depth - 1) commas
        | ',' when depth = 0 -> closed (at + 1) depth (at :: commas)
        | _ -> closed (past at) depth commas
    in
    let rec spread raw_from at =
      if at >= size then [ String.sub raw raw_from (size - raw_from) ]
      else
        match raw.[at] with
        | '{' -> (
            match closed (at + 1) 0 [] with
            | Some (close, (_ :: _ as commas)) ->
                let before = String.sub raw raw_from (at - raw_from) and after = String.sub raw (close + 1) (size - close - 1) in
                let rec pieces from = function [] -> [ String.sub raw from (close - from) ] | comma :: more -> String.sub raw from (comma - from) :: pieces (comma + 1) more in
                List.map (fun piece -> before ^ piece ^ after) (pieces (at + 1) commas)
            | Some (close, []) when close > at + 1 && Option.is_some (List.find_opt (fun at -> raw.[at] = '.' && raw.[at + 1] = '.') (List.init (close - at - 1) (fun more -> at + 1 + more))) -> raise (Unread "a {a..b} range")
            | Some (_, []) | None -> spread raw_from (at + 1))
        | _ -> spread raw_from (past at)
    in
    spread 0 0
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
        | '&', _ -> lex (at + 1) (Joint Behind :: tokens)
        | '|', Some '|' -> lex (at + 2) (Joint Or :: tokens)
        | '|', Some '&' -> raise (Unread "|&")
        | '|', _ -> lex (at + 1) (Joint Pipe :: tokens)
        | ('(' | ')'), _ -> raise (Unread "a subshell")
        | ('<' | '>'), _ -> redirect at tokens
        | '0' .. '9', _ when (let stop = named at in stop < n && (text.[stop] = '<' || text.[stop] = '>') && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub text at (stop - at))) ->
            redirect (named at) tokens
        | _ -> (
            let read, after = word at in
            match braced (String.sub text at (after - at)) with
            | [ _ ] -> lex after (Word read :: tokens)
            | several ->
                let words = List.concat_map (fun raw -> List.concat_map (fun (_, command) -> List.drop 1 command.words) (items (": " ^ raw))) several in
                if List.compare_length_with words 256 > 0 then raise (Unread "braces that make too many words");
                lex after (List.rev_append (List.map (fun word -> Word word) words) tokens)))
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
          let plain name = Option.bind (plain name) (fun name -> match (Derived.Word.read Login.of_json name, Derived.Word.read Steering.of_json name) with None, None -> Some name | _ -> None) in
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
  let blocks = ref 0 in
  let rec parse ?(within = []) ?(standing = Later) tokens joint current items =
    let kept =
      match current = empty with
      | true -> items
      | false ->
          let looped = List.exists (function Loop _ -> true | Once _ | Branch _ -> false) within in
          let goes = Option.bind (List.nth_opt current.words 0) literal in
          if looped && Option.bind goes (Derived.Word.read Program.of_json) = Some Program.Cd then raise (Unread "a cd inside a loop");
          (joint, { current with within; standing }) :: items
    in
    let opened keyword =
      incr blocks;
      let rec whole = function Branch _ :: more -> whole more | parts -> parts in
      match (keyword : Keyword.t) with
      | While | Until -> Loop !blocks :: within
      | If | Opening_brace -> Once !blocks :: within
      | Then | Elif | Else | Do -> Branch !blocks :: whole within
      | Fi | Done | Closing_brace -> List.drop 1 (whole within)
      | Not | For | Within | Case | Select | Function -> within
    in
    match tokens with
    | [] -> List.rev kept
    | Joint next :: rest ->
        let standing = match current = empty with true -> standing | false -> Later in
        parse ~within ~standing rest (match current = empty with true -> (match joint with Seq | Behind -> next | _ -> joint) | false -> next) empty kept
    | (Out | In | Dups) :: Word target :: rest ->
        let descriptor word =
          match Option.map String.to_seq (literal word) with
          | Some digits when not (Seq.is_empty digits) && Seq.for_all (function '0' .. '9' | '-' -> true | _ -> false) digits -> `Descriptor
          | Some _ | None -> `File
        in
        let redirect = match List.hd tokens with Out -> Into target | In -> From target | _ -> (match descriptor target with `Descriptor -> Dup | `File -> Into target) in
        parse ~within ~standing rest joint { current with redirects = current.redirects @ [ redirect ] } items
    | (Out | In | Dups) :: _ -> raise (Unread "a redirect without a target")
    | Body index :: rest -> parse ~within ~standing rest joint { current with redirects = current.redirects @ [ Here (Option.value ~default:[] (Hashtbl.find_opt bodies index)) ] } items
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
        | Some assigned, _, _ -> parse ~within ~standing rest joint { current with assigns = current.assigns @ [ assigned ] } items
        | None, [], Some ((If | Then | Elif | Else | Fi | While | Until | Do | Done | Not | Opening_brace | Closing_brace) as keyword) -> parse ~within:(opened keyword) ~standing:(match keyword with Fi | Done | Closing_brace -> Later | Not -> standing | _ -> Head) rest joint current items
        | None, [], Some ((For | Within | Case | Select | Function) as keyword) -> raise (Unread ("a " ^ Derived.Word.said Keyword.to_json keyword ^ " statement"))
        | None, _, _ -> parse ~within ~standing rest joint { current with words = current.words @ [ word ] } items)
  in
  parse (unrolled `Starting (lex 0 [])) Seq empty []

let program_of word = Option.bind (literal word) (Derived.Word.read Program.of_json)

(** What a shell holds as a script goes on: [seen] answers what a command does in it, [changed] how it leaves it. *)
let traced ~merged ~start ~seen ~changed items =
  let rec go here after frames = function
    | [] -> []
    | (joint, command) :: rest ->
        let rec left after = function (part, outer) :: frames when not (List.mem part command.within) -> left (merged after outer) frames | frames -> (after, frames) in
        let settled, frames' = left after frames in
        let here = match List.compare_lengths frames frames' with 0 -> here | _ -> settled in
        let now = match joint with And -> here | Seq | Or | Pipe | Behind -> settled in
        let entered = List.filter (fun part -> not (List.mem_assoc part frames')) command.within in
        let frames = List.map (fun part -> (part, settled)) entered @ frames' in
        let after = match entered with [] -> settled | _ :: _ -> now in
        let next = changed now ~rest command in
        let piped = (joint = Pipe && command.standing = Later) || match rest with (Pipe, _) :: _ -> true | _ -> false in
        let behind = List.exists (fun (joint, _) -> joint = Behind) rest in
        let chained = (joint = And && command.standing = Later) || behind in
        let either = merged after next in
        let leaves = List.mem (Option.bind (List.nth_opt command.words 0) program_of) Program.[ Some Exit; Some Return ] in
        let here', after' =
          match (piped, joint, command.standing) with
          | true, _, _ -> (either, either)
          | false, Or, Later when leaves && (not behind) && entered = [] && List.compare_lengths frames frames' = 0 -> (here, here)
          | false, Or, Later -> (either, either)
          | false, _, _ -> (next, match chained with true -> either | false -> next)
        in
        seen now ~joint command :: go here' after' frames rest
  in
  go start start [] items

(** The names a command gives a value or takes one from, beyond its own run. *)
let renamed command =
  let named = List.filter_map (fun word -> List.nth_opt (String.split_on_char '=' (rendered word)) 0) in
  match (command.words, Option.bind (List.nth_opt command.words 0) program_of) with
  | [], _ -> List.map fst command.assigns
  | _ :: args, Some (Program.Read | Export | Unset) -> named args
  | _ :: _, _ -> []

(** The names a loop's rounds give a new value: what they held before a round is not known. *)
let unsteady items = List.concat_map (fun (_, command) -> match List.exists (function Loop _ -> true | Once _ | Branch _ -> false) command.within with true -> renamed command | false -> []) items

let subs words = List.concat_map (fun word -> List.filter_map (function Sub inner -> Some inner | Text _ | Var _ -> None) word.parts) words

(** Which files a call of a text tool shows, when it surely only reads. *)
let looked name args =
  let settled word =
    let steady = Re.compile (Re.Perl.re ~opts:[ `Dotall ] "^(?:[^*?\\[]*$|[a-zA-Z0-9_./~])") in
    let below = Re.compile (Re.str "/") in
    match word.parts with
    | Var name :: Text rest :: [] when Re.execp ~len:1 below rest && List.mem (Derived.Word.read Login.of_json name) Login.[ Some Home; Some Pwd ] -> Some (rest, word)
    | _ -> Option.bind (literal word) (fun text -> match word.quoting with Bare when not (Re.execp steady text) -> None | Bare | Quoted -> Some (text, word))
  in
  Option.bind (Derived.Word.read Text_tool.of_json name) (fun tool ->
      let words = List.filter_map settled args in
      match List.compare_lengths words args with 0 -> Text_tool.looks tool words | _ -> None)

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
  let lettered letter arg =
    let text = rendered arg in
    match (String.to_seq text |> Seq.take 2 |> List.of_seq) with '-' :: '-' :: _ -> false | '-' :: _ -> String.contains text letter | _ -> false
  in
  let rec run scratch ~stdin name args =
    let paths = List.filter (fun arg -> not (String.starts_with ~prefix:"-" (rendered arg))) args in
    let all_scratch change = Option.fold ~none:Reads ~some:(fun arg -> Changes (change (rendered arg))) (List.find_opt (fun arg -> scratched scratch arg = `Elsewhere) paths) in
    match Derived.Word.read Program.of_json name with
    | Some
        ( Ls | Cat | Head | Tail | Wc | Pwd | Which | Stat | Du | Df | Grep | Egrep | Fgrep | Echo | Printf | True | False | Colon | Test | Bracket
        | Double_bracket | Exit | Return | Cd | Basename | Dirname | Cut | Tr | Diff | Cmp | Jq | Sleep | Read | Shift | Set | Export | Unset | Mdfind | Uname
        | Whoami | Arch | Sw_vers | Printenv ) ->
        Reads
    | Some Rg ->
        let runs text = Long_option.(begins Hostname_bin text || (begins Pre text && not (begins Pretty text))) in
        if List.exists (fun arg -> runs (rendered arg)) args then Changes (Runs name) else Reads
    | Some File -> if List.exists (fun arg -> lettered 'C' arg || Long_option.(begins Compile) (rendered arg)) args then Changes (Writes_into name) else Reads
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
          | "-t" :: prefix :: more when not (String.contains prefix '/') -> flags more
          | other :: _ -> Changes (Temp_outside other)
        in
        flags (List.map rendered args)
    | Some (Rm | Rmdir | Unlink) -> all_scratch (fun path -> Removes path)
    | Some (Touch | Mkdir | Tee) -> all_scratch (fun path -> Writes_into path)
    | Some (Mv | Install) -> all_scratch (fun path -> Moves path)
    | Some Ln -> Changes (Moves (Option.fold ~none:name ~some:rendered (List.nth_opt (List.rev paths) 0)))
    | Some Cp when List.exists (fun arg -> lettered 't' arg || Long_option.(begins Target) (rendered arg)) args -> Changes (Moves name)
    | Some Cp -> (
        match List.rev paths with last :: _ when scratched scratch last = `Scratch -> Reads | last :: _ -> Changes (Moves (rendered last)) | [] -> Changes (Moves name))
    | Some Git -> (
        match List.map literal args with
        | Some "--no-pager" :: Some sub :: rest | Some sub :: rest ->
            (match List.mem sub [ "status"; "log"; "diff"; "show"; "rev-parse"; "ls-files"; "blame"; "grep"; "describe"; "shortlog"; "cat-file" ] && List.for_all (function Some word -> not (List.exists (fun flag -> String.starts_with ~prefix:flag word) [ "--output"; "-O"; "--open-files"; "--ext-diff" ] || word = "-o") | None -> true) rest with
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
    | None -> Option.fold ~none:(Changes (Runs name)) ~some:(fun _ -> Reads) (looked name args)
  and command scratch ~joint (command : command) =
    let steered =
      List.find_map
        (fun (name, value) ->
          let family = List.exists (fun prefix -> String.starts_with ~prefix name) [ "GIT_"; "LD_"; "DYLD_"; "GH_"; "RIPGREP_"; "BASH_FUNC_" ] in
          match (Derived.Word.read Steering.of_json name, literal value) with
          | None, _ when not family -> None
          | (None | Some (Pager | Editor | Visual | Browser)), Some still when Option.is_some (Derived.Word.read Still.of_json still) -> None
          | (None | Some _), _ -> Some (Changes (Unfollowed ("another " ^ name))))
        (command.assigns
        @ List.filter_map
            (fun word ->
              let text = rendered word in
              Option.map
                (fun at -> (String.sub text 0 at, { word with parts = [ Text (String.sub text (at + 1) (String.length text - at - 1)) ] }))
                (String.index_opt text '='))
            (match renamed command with [] -> [] | _ :: _ -> List.drop 1 command.words)
        @ (match command.words with [] -> [] | _ :: _ -> List.filter_map (fun name -> if List.exists (fun word -> literal word = Some name) command.words then Some (name, { parts = [ Var name ]; quoting = Bare }) else None) (renamed command)))
    in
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
      (inner @ Option.to_list steered @ redirected
      @
      match command.words with
      | [] -> []
      | _ :: [ flag ] when Option.bind (literal flag) (Derived.Word.read Flag.of_json) = Some Flag.Version -> [ Reads ]
      | name :: args -> [ Option.fold ~none:(Changes (Unfollowed ("a command named by " ^ rendered name))) ~some:(fun name -> run scratch ~stdin name args) (literal name) ])
  in
  let lexed = items in
  let read items =
    let fleeting = unsteady items in
    let changed scratch ~rest command =
      let guard =
        match rest with (Or, { words = guard :: _; standing = Later; _ }) :: _ when List.mem (program_of guard) Program.[ Some Exit; Some Return ] -> `Guarded | _ -> `Unguarded
      in
      let made (name, (value : word)) =
        match (value.parts, guard, command.words) with
        | [ Sub inner ], `Guarded, [] when not (List.mem name fleeting) -> (
            match lexed inner with
            | [ (_, { words = made :: flags; assigns = []; redirects = []; _ }) ]
              when program_of made = Some Program.Mktemp && List.for_all (fun flag -> List.mem (literal flag) [ Some "-d"; Some "-q" ]) flags ->
                Some name
            | _ | (exception Unread _) -> None)
        | _ -> None
      in
      let gone = renamed command @ List.map fst command.assigns in
      List.filter_map made command.assigns @ List.filter (fun name -> not (List.mem name gone)) scratch
    in
    first
      (traced ~merged:(fun some others -> List.filter (fun name -> List.mem name others) some) ~start:[] ~seen:(fun scratch ~joint current -> command scratch ~joint current) ~changed items)
  in
  match read (items script) with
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

(** What a shell holds at one place of a script, as far as it is known. *)
type held = {
  folders : string option list;  (** Where it may stand; none for a folder that is not known. *)
  given : string list;  (** Names the script gave a value: what they show is the script's, not the environment's. *)
  scratch : string list;  (** Names that hold a temp folder the script made. *)
  renewed : string list;  (** Names the script may have changed. *)
}

let exposure ground reading =
  let at_folder folder = { folders = [ Some folder ]; given = []; scratch = []; renewed = [] } in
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
  let lowercase name = String.equal name (String.lowercase_ascii name) in
  let rec reads state script =
    let spot ~cwd { scratch; renewed; _ } word =
      let texts parts = List.fold_right (fun part rest -> match (part, rest) with Text text, Some rest -> Some (text ^ rest) | (Text _ | Var _ | Sub _), _ -> None) parts (Some "") in
      let at folder rest = Option.fold ~none:`Unplaced ~some:(fun rest -> `Path (folder ^ rest)) (texts rest) in
      match word.parts with
      | Var name :: rest when List.mem name scratch ->
          Option.fold ~none:`Unplaced
            ~some:(fun tail -> match List.mem Filename.parent_dir_name (String.split_on_char '/' tail) with true -> `Unplaced | false -> `Scratch)
            (texts rest)
      | Var name :: rest -> (
          match Derived.Word.read Login.of_json name with
          | Some (Home | Pwd) when List.mem name renewed -> `Unplaced
          | Some Home -> at ground.home rest
          | Some Pwd -> Option.fold ~none:`Unplaced ~some:(fun cwd -> at cwd rest) cwd
          | Some (Oldpwd | User | Logname | Shell | Path | Tmpdir | Lang | Term) | None -> `Unplaced)
      | parts ->
          Option.fold ~none:`Unplaced
            ~some:(fun text ->
              match String.to_seq text () with
              | Seq.Cons ('~', after) -> (
                  match after () with (Seq.Nil | Seq.Cons ('/', _)) when List.mem (Derived.Word.said Login.to_json Home) renewed -> `Unplaced | Seq.Nil | Seq.Cons ('/', _) -> `Path (ground.home ^ String.sub text 1 (String.length text - 1)) | Seq.Cons _ -> `Unplaced)
              | Seq.Cons ('/', _) -> `Path text
              | Seq.Cons _ | Seq.Nil -> Option.fold ~none:`Unplaced ~some:(fun cwd -> `Path (Filename.concat cwd text)) cwd)
            (texts parts)
    in
    let located ~depth ~cwd state word = match spot ~cwd state word with `Path path -> reached depth path | `Scratch -> [] | `Unplaced -> [ Unplaced (rendered word) ] in
    let flagged word = match String.to_seq (rendered word) () with Seq.Cons ('-', _) -> true | Seq.Cons _ | Seq.Nil -> false in
    let plainly name = match List.mem (Filename.dirname name) [ "/bin"; "/usr/bin"; "/usr/local/bin"; "/opt/homebrew/bin" ] with true -> Filename.basename name | false -> name in
    let known (command : command) =
      match command.words with
      | [] -> (None, [])
      | name :: args ->
          (Option.bind (literal name) (fun name -> Derived.Word.read Program.of_json (plainly name)), args)
    in
    let seen state (command : command) cwd =
          let words = List.map snd command.assigns @ command.words @ List.filter_map (function Into word | From word -> Some word | Dup | Here _ -> None) command.redirects in
          let inner = List.concat_map (reads { state with folders = [ cwd ] }) (subs words) in
          let environment =
            List.filter_map
              (function
                | Var name when not (List.mem name state.given || List.mem name state.scratch) -> (
                    match (Derived.Word.read Login.of_json name, String.to_seq name ()) with
                    | Some _, _ -> None
                    | None, Seq.Cons (('A' .. 'Z' | 'a' .. 'z' | '_'), _) -> Some Environment
                    | None, (Seq.Cons _ | Seq.Nil) -> None)
                | Var _ | Text _ | Sub _ -> None)
              (List.concat_map (fun word -> word.parts) words)
          in
          let fed = List.concat_map (function From word -> located ~depth:`Shallow ~cwd state word | Into _ | Dup | Here _ -> []) command.redirects in
          let here = List.concat_map (function Here lines -> lines | Into _ | From _ | Dup -> []) command.redirects in
          let program, args = known command in
          let paths = List.filter (fun word -> not (flagged word)) args in
          let attached =
            List.filter_map
              (fun word ->
                match word.parts with
                | Text shown :: rest ->
                    let from at = { word with parts = List.filter (fun part -> part <> Text "") (Text (String.sub shown at (String.length shown - at)) :: rest) } in
                    (match (String.index_opt shown '=', rest) with
                    | Some equals, _ -> Some (from (equals + 1))
                    | None, _ :: _ -> Some { word with parts = rest }
                    | None, [] -> Option.map from (String.index_opt shown '/'))
                | _ -> None)
              (List.filter flagged args)
          in
          let folder depth = Option.fold ~none:[ Unplaced "the folder it runs in" ] ~some:(reached depth) cwd in
          let metadata found = List.filter (function Personal _ -> false | Secret _ | Around_secret _ | Environment | Unplaced _ -> true) found in
          let content depth words = List.concat_map (located ~depth ~cwd state) (words @ attached) in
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
            match (searched, List.for_all (fun word -> match spot ~cwd state word with `Path path -> Sys.file_exists path | `Scratch | `Unplaced -> true) searched) with
            | _ :: _, true -> []
            | [], _ | _, false -> folder `Deep
          in
          let found =
            match program with
            | Some ((Du | File | Wc) as listing) when List.exists (fun word -> long [ "--files" ] word || (listing = File && short [ 'f' ] word)) args -> content `Shallow paths
            | Some (Ls | Du) -> metadata (match paths with [] -> folder `Shallow | _ :: _ -> List.concat_map (located ~depth:`Shallow ~cwd state) paths)
            | Some (Stat | File | Wc | Test | Bracket | Double_bracket) -> metadata (List.concat_map (located ~depth:`Shallow ~cwd state) paths)
            | Some (Cat | Head | Tail | Diff | Cmp | Cut) -> (content `Shallow paths)
            | Some (Grep | Egrep | Fgrep) -> (
                match List.exists (fun word -> short [ 'r'; 'R' ] word || long [ "--recursive"; "--dereference-recursive" ] word) args with
                | true -> (content `Deep searched @ around)
                | false -> (content `Shallow searched))
            | Some Rg -> (content `Deep searched @ around)
            | Some Jq -> ((match List.exists (fun word -> contains "env" (String.lowercase_ascii (rendered word))) paths with true -> [ Environment ] | false -> []) @ content `Shallow (List.drop 1 paths))
            | Some Sqlite3 ->
                let queries = String.lowercase_ascii (String.concat " " (List.map rendered (List.drop 1 paths) @ here)) in
                ((match List.exists (fun needle -> contains needle queries) [ "readfile("; "attach" ] with true -> [ Unplaced "a file its query opens" ] | false -> []) @ content `Shallow (List.filteri (fun at _ -> at = 0) paths))
            | Some Git -> (content `Shallow paths @ folder `Shallow)
            | Some (Cp | Mv | Ln | Install) -> (content `Shallow (List.filteri (fun at _ -> at < List.length paths - 1) paths))
            | Some (Env | Printenv) -> ([ Environment ])
            | Some Set -> ((match args with [] -> [ Environment ] | _ :: _ -> []))
            | Some Export -> ((match List.for_all flagged args || List.exists (short [ 'p' ]) args with true -> [ Environment ] | false -> []))
            | Some (Echo | Printf) -> List.filter (function Secret _ -> true | Around_secret _ | Environment | Personal _ | Unplaced _ -> false) (List.concat_map (located ~depth:`Shallow ~cwd state) (List.filter (fun word -> globbed (rendered word)) paths))
            | Some
                ( Pwd | Which | Df | True | False | Colon | Exit | Return | Basename | Dirname | Tr | Sleep | Read | Shift | Unset | Mdfind | Gh | Mktemp | Rm
                | Rmdir | Unlink | Touch | Mkdir | Tee | Uname | Whoami | Arch | Sw_vers | Date | Opam | Cd ) ->
                []
            | None -> (
                let files = List.concat_map (located ~depth:`Shallow ~cwd state) in
                match Option.bind (Option.bind (List.nth_opt command.words 0) literal) (fun name -> looked (plainly name) args) with
                | Some (Contents words) -> files words
                | Some (Facts []) -> metadata (folder `Shallow)
                | Some (Facts words) -> metadata (files words)
                | Some Nothing | None -> [])
          in
          inner @ environment @ fed @ found
    in
    let changed fleeting state ~rest:_ command =
      let program, args = known command in
      let gone = renamed command in
      let still names = List.filter (fun name -> not (List.mem name gone)) names in
      let made (name, (value : word)) =
        match (value.parts, command.words) with
        | [ Sub inner ], [] when not (List.mem name fleeting) -> (
            match items inner with
            | [ (_, { words = made :: _; _ }) ] when program_of made = Some Program.Mktemp -> Some name
            | _ | (exception Unread _) -> None)
        | _ -> None
      in
      let valued =
        match program with
        | None -> (match command.words with [] -> gone | _ :: _ -> [])
        | Some Export -> List.filter (fun name -> List.exists (fun word -> String.starts_with ~prefix:(name ^ "=") (rendered word)) args) gone
        | Some Read when not (List.exists (function From _ -> true | Into _ | Dup | Here _ -> false) command.redirects) -> gone
        | Some Read -> List.filter lowercase gone
        | Some Unset -> gone
        | Some _ -> []
      in
      let folder cwd =
        match (List.exists (fun word -> Option.is_some (Option.bind (literal word) (Derived.Word.read Folder_before.of_json))) args, List.filter (fun word -> not (flagged word)) args) with
        | true, _ | false, _ :: _ :: _ -> None
        | false, [] -> if List.mem (Derived.Word.said Login.to_json Home) state.renewed then None else Some ground.home
        | false, [ folder ] -> (
            match spot ~cwd state folder with
            | `Path path -> Option.bind (real path) (fun found -> if Sys.is_directory found then Some found else None)
            | `Scratch | `Unplaced -> None)
      in
      {
        folders = (match program with Some Cd -> List.sort_uniq compare (List.map folder state.folders) | Some _ | None -> state.folders);
        given = valued @ state.given;
        scratch = List.filter_map made command.assigns @ still state.scratch;
        renewed = gone @ state.renewed;
      }
    in
    match items script with
    | found ->
        let fleeting = unsteady found in
        let merged some others =
          {
            folders = List.sort_uniq compare (some.folders @ others.folders);
            given = List.filter (fun name -> List.mem name others.given || lowercase name) some.given @ List.filter lowercase others.given;
            scratch = List.filter (fun name -> List.mem name others.scratch) some.scratch;
            renewed = List.sort_uniq String.compare (some.renewed @ others.renewed);
          }
        in
        List.concat
          (traced ~merged
             ~start:{ state with renewed = fleeting @ state.renewed }
             ~seen:(fun state ~joint:_ command -> List.concat_map (seen state command) state.folders)
             ~changed:(changed fleeting) found)
    | exception Unread why -> [ Unplaced why ]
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
    | Script script -> reads (at_folder ground.home) script
    | Contained { folder; script } -> reads (at_folder folder) script
    | Contents file -> at `Shallow file
    | Names folder -> List.filter (function Personal _ -> false | Secret _ | Around_secret _ | Environment | Unplaced _ -> true) (at `Shallow folder)
    | Tree folder -> at `Deep folder
    | Mention text -> (
        match (String.to_seq text (), reads (at_folder ground.home) text) with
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

