module Program = struct
  (** A program that only reads, with the arguments this reading lets through. *)
  type reader =
    | Ls [@name "ls"]
    | Cat [@name "cat"]
    | Head [@name "head"]
    | Tail [@name "tail"]
    | Grep [@name "grep"]
    | Wc [@name "wc"]
    | Diff [@name "diff"]
    | Pwd [@name "pwd"]
    | Echo [@name "echo"]
    | Which [@name "which"]
    | Stat [@name "stat"]
    | Jq [@name "jq"]
    | Rg [@name "rg"]
    | Sort [@name "sort"]
    | Tree [@name "tree"]
    | File [@name "file"]
    | Uniq [@name "uniq"]
    | Find [@name "find"]
    | Sed [@name "sed"]
    | Awk [@name "awk"]
  [@@deriving json] [@@compact_variants]

  (** What git does that only reads. *)
  module Git = struct
    type t = Status [@name "status"] | Log [@name "log"] | Diff [@name "diff"] | Show [@name "show"] | Branch [@name "branch"] [@@deriving json] [@@compact_variants]
  end

  type t = Reads of reader | Git of Git.t

  let to_string = function Reads reader -> Derived.Word.said reader_to_json reader | Git git -> "git " ^ Derived.Word.said Git.to_json git
end

(** A long option of sed, which a read-only sed may take. *)
module Sed_option = struct
  type t =
    | Ends [@name "--"]
    | Expression [@name "--expression"]
    | Quiet [@name "--quiet"]
    | Silent [@name "--silent"]
    | Posix [@name "--posix"]
    | Debug [@name "--debug"]
    | Sandbox [@name "--sandbox"]
    | Regexp_extended [@name "--regexp-extended"]
    | Separate [@name "--separate"]
    | Unbuffered [@name "--unbuffered"]
    | Null_data [@name "--null-data"]
    | Zero_terminated [@name "--zero-terminated"]
    | Line_length [@name "--line-length"]
  [@@deriving json] [@@compact_variants]
end

module Command = struct
  (** A run of a word's characters: taken as written, or an unquoted glob or tilde the shell expands. *)
  type segment = Literal of string | Pattern of string

  type word = segment list

  (** Where a character of a word came from, which decides what the shell does with it. *)
  type origin = Bare | Quoted | Glob

  type side = Out | In
  type target = Write | Append | Read
  type redirect = File of { fd : int; target : target; word : word } | Dup of { fd : int; side : side; onto : string }
  type simple = { assigns : (string * word) list; words : word list; redirects : redirect list }
  type joint = Then | And | Or | Pipe
  type t = { first : simple; rest : (joint * simple) list }

  (** A word the shell reserves for the compound commands this reading leaves outside. *)
  type reserved =
    | If [@name "if"]
    | Then_word [@name "then"]
    | Else [@name "else"]
    | Elif [@name "elif"]
    | Fi [@name "fi"]
    | Do [@name "do"]
    | Done [@name "done"]
    | Case [@name "case"]
    | Esac [@name "esac"]
    | While [@name "while"]
    | Until [@name "until"]
    | For [@name "for"]
    | In [@name "in"]
    | Function [@name "function"]
    | Select [@name "select"]
    | Time [@name "time"]
    | Coproc [@name "coproc"]
    | Opening_brace [@name "{"]
    | Closing_brace [@name "}"]
    | Not [@name "!"]
    | Opening_test [@name "[["]
    | Closing_test [@name "]]"]
  [@@deriving of_json] [@@compact_variants]
  type token = Word of (char * origin) list | Joint of joint | Newline | Redirect of int option * [ `Write | `Append | `Read | `Dup of side ]

  let parse text =
    let exception Outside in
    let n = String.length text in
    let rec word at chars =
      match at < n with
      | false -> (chars, at)
      | true -> (
          match text.[at] with
          | ' ' | '\t' | '\n' | ';' | '&' | '|' | '<' | '>' | '(' | ')' -> (chars, at)
          | '\'' -> (
              match String.index_from_opt text (at + 1) '\'' with
              | None -> raise Outside
              | Some close -> word (close + 1) (List.rev_append (List.map (fun c -> (c, Quoted)) (List.of_seq (String.to_seq (String.sub text (at + 1) (close - at - 1))))) chars))
          | '"' -> double (at + 1) chars
          | '\\' when at + 1 < n && text.[at + 1] <> '\n' -> word (at + 2) ((text.[at + 1], Quoted) :: chars)
          | '\\' -> raise Outside
          | ('*' | '?' | '[' | ']' | '~') as c -> word (at + 1) ((c, Glob) :: chars)
          | '$' | '`' | '{' | '}' | '!' -> raise Outside
          | '#' when chars = [] -> raise Outside
          | c -> word (at + 1) ((c, Bare) :: chars))
    and double at chars =
      match at < n with
      | false -> raise Outside
      | true -> (
          match (text.[at], if at + 1 < n then Some text.[at + 1] else None) with
          | '"', _ -> word (at + 1) chars
          | ('$' | '`'), _ -> raise Outside
          | '\\', Some (('$' | '`' | '"' | '\\') as c) -> double (at + 2) ((c, Quoted) :: chars)
          | '\\', (Some '\n' | None) -> raise Outside
          | c, _ -> double (at + 1) ((c, Quoted) :: chars))
    in
    let rec lex at tokens =
      match at < n with
      | false -> List.rev tokens
      | true -> (
          let next = if at + 1 < n then Some text.[at + 1] else None in
          match (text.[at], next) with
          | (' ' | '\t'), _ -> lex (at + 1) tokens
          | '\n', _ -> lex (at + 1) (Newline :: tokens)
          | ';', _ -> lex (at + 1) (Joint Then :: tokens)
          | '&', Some '&' -> lex (at + 2) (Joint And :: tokens)
          | '|', Some '|' -> lex (at + 2) (Joint Or :: tokens)
          | '|', Some '&' | '&', _ | ('(' | ')'), _ -> raise Outside
          | '|', _ -> lex (at + 1) (Joint Pipe :: tokens)
          | ('<' | '>'), _ -> redirect at None tokens
          | '0' .. '9', _ -> (
              let rec digits stop = match stop < n with true -> (match text.[stop] with '0' .. '9' -> digits (stop + 1) | _ -> stop) | false -> stop in
              let stop = digits at in
              match if stop < n then Some text.[stop] else None with
              | Some ('<' | '>') when stop - at <= 4 -> redirect stop (Some (int_of_string (String.sub text at (stop - at)))) tokens
              | _ ->
                  let chars, after = word at [] in
                  lex after (Word (List.rev chars) :: tokens))
          | _ ->
              let chars, after = word at [] in
              lex after (Word (List.rev chars) :: tokens))
    and redirect at fd tokens =
      let op, after =
        match (text.[at], if at + 1 < n then Some text.[at + 1] else None) with
        | '>', Some '>' -> (`Append, at + 2)
        | '>', Some '&' -> (`Dup Out, at + 2)
        | '<', Some '&' -> (`Dup In, at + 2)
        | '>', Some '|' | '<', Some ('<' | '>') -> raise Outside
        | '>', _ -> (`Write, at + 1)
        | _ -> (`Read, at + 1)
      in
      lex after (Redirect (fd, op) :: tokens)
    in
    let segments chars =
      List.fold_right
        (fun (c, origin) segments ->
          match (origin, segments) with
          | (Bare | Quoted), Literal text :: rest -> Literal (String.make 1 c ^ text) :: rest
          | Glob, Pattern text :: rest -> Pattern (String.make 1 c ^ text) :: rest
          | (Bare | Quoted), rest -> Literal (String.make 1 c) :: rest
          | Glob, rest -> Pattern (String.make 1 c) :: rest)
        chars []
    in
    let rendered word = String.concat "" (List.map (function Literal text | Pattern text -> text) word) in
    let assignment chars =
      let rec name taken = function
        | ('=', Bare) :: value when taken <> [] -> Some (String.of_seq (List.to_seq (List.rev taken)), segments value)
        | ((('A' .. 'Z' | 'a' .. 'z' | '_') as c), Bare) :: more -> name (c :: taken) more
        | (('0' .. '9' as c), Bare) :: more when taken <> [] -> name (c :: taken) more
        | _ -> None
      in
      name [] chars
    in
    let rec simple current = function
      | Redirect (fd, op) :: Word target :: rest ->
          let target = match target with [] -> [ Literal "" ] | chars -> segments chars in
          let redirect =
            match op with
            | `Write -> File { fd = Option.value ~default:1 fd; target = Write; word = target }
            | `Append -> File { fd = Option.value ~default:1 fd; target = Append; word = target }
            | `Read -> File { fd = Option.value ~default:0 fd; target = Read; word = target }
            | `Dup side -> (
                match target with
                | [ Literal onto ] when onto = "-" || (onto <> "" && String.length onto <= 4 && String.for_all (function '0' .. '9' -> true | _ -> false) onto) ->
                    Dup { fd = Option.value ~default:(match side with Out -> 1 | In -> 0) fd; side; onto }
                | _ -> raise Outside)
          in
          simple { current with redirects = current.redirects @ [ redirect ] } rest
      | Redirect _ :: _ -> raise Outside
      | Word chars :: rest -> (
          match (current.words, assignment chars) with
          | [], Some assigned -> simple { current with assigns = current.assigns @ [ assigned ] } rest
          | [], None -> (
              let program = match chars with [] -> [ Literal "" ] | chars -> segments chars in
              match Derived.Word.read reserved_of_json (rendered program) with
              | Some _ -> raise Outside
              | None -> simple { current with words = [ program ] } rest)
          | _ :: _, _ -> simple { current with words = current.words @ [ (match chars with [] -> [ Literal "" ] | chars -> segments chars) ] } rest)
      | (Joint _ | Newline) :: _ | [] as rest -> (
          match current with { assigns = []; words = []; redirects = [] } -> raise Outside | _ -> (current, rest))
    in
    let rec skipped = function Newline :: rest -> skipped rest | rest -> rest in
    let empty = { assigns = []; words = []; redirects = [] } in
    let rec joined taken = function
      | [] -> List.rev taken
      | Joint Then :: rest | Newline :: rest -> (
          match skipped rest with
          | [] -> List.rev taken
          | rest ->
              let next, rest = simple empty rest in
              joined ((Then, next) :: taken) rest)
      | Joint joint :: rest ->
          let next, rest = simple empty (skipped rest) in
          joined ((joint, next) :: taken) rest
      | (Word _ | Redirect _) :: _ -> raise Outside
    in
    match
      let first, rest = simple empty (skipped (lex 0 [])) in
      { first; rest = joined [] rest }
    with
    | command -> Some command
    | exception Outside -> None

  let to_string t =
    let literal ~program text =
      match
        text <> ""
        && String.for_all
             (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '.' | '/' | ':' | '@' | '%' | '+' | ',' | '-' -> true | '=' -> not program | _ -> false)
             text
      with
      | true -> text
      | false -> "'" ^ String.concat "'\\''" (String.split_on_char '\'' text) ^ "'"
    in
    let word ~program word = String.concat "" (List.mapi (fun at -> function Literal text -> literal ~program:(program && at = 0) text | Pattern text -> text) word) in
    let redirect = function
      | File { fd; target; word = target_word } ->
          let default, op = match target with Write -> (1, ">") | Append -> (1, ">>") | Read -> (0, "<") in
          (if fd = default then "" else string_of_int fd) ^ op ^ word ~program:false target_word
      | Dup { fd; side; onto } ->
          let default, op = match side with Out -> (1, ">&") | In -> (0, "<&") in
          (if fd = default then "" else string_of_int fd) ^ op ^ onto
    in
    let simple { assigns; words; redirects } =
      String.concat " "
        (List.map (fun (name, value) -> name ^ "=" ^ word ~program:false value) assigns
        @ List.mapi (fun at given -> word ~program:(at = 0) given) words
        @ List.map redirect redirects)
    in
    String.concat ""
      (simple t.first :: List.map (fun (joint, next) -> (match joint with Then -> "; " | And -> " && " | Or -> " || " | Pipe -> " | ") ^ simple next) t.rest)
end

type t = Programs of Program.t * Program.t list | Exact of string

let of_command text =
  let exception Unsafe in
  let starts prefix text = String.starts_with ~prefix text in
  let clustered forbidden arg = String.length arg > 1 && arg.[0] = '-' && arg.[1] <> '-' && String.exists (fun c -> String.contains forbidden c) arg in
  let refusing ~short ~long args =
    let abbreviates arg full =
      match String.split_on_char '=' arg with name :: _ when String.length name > 2 && starts "--" name -> starts name full || starts full name | _ -> false
    in
    match List.exists (fun arg -> clustered short arg || List.exists (abbreviates arg) long) args with true -> raise Unsafe | false -> ()
  in
  let sed_script script =
    let n = String.length script in
    let at_or_end at = if at < n then Some script.[at] else None in
    let rec to_line at = match at_or_end at with None -> n | Some '\n' -> at + 1 | Some _ -> to_line (at + 1) in
    let rec to_label at = match at_or_end at with None -> n | Some (';' | '\n') -> at | Some _ -> to_label (at + 1) in
    let rec digits at = match at_or_end at with Some '0' .. '9' -> digits (at + 1) | _ -> at in
    let rec blank at = match at_or_end at with Some (' ' | '\t') -> blank (at + 1) | _ -> at in
    let rec regex at delimiter =
      match at_or_end at with
      | None | Some '\n' -> raise Unsafe
      | Some '\\' -> regex (at + 2) delimiter
      | Some '[' ->
          let opened = match at_or_end (at + 1) with Some '^' -> at + 2 | _ -> at + 1 in
          let from = match at_or_end opened with Some ']' -> opened + 1 | _ -> opened in
          (match String.index_from_opt script (min from n) ']' with
          | Some close when String.contains (String.sub script at (close - at + 1)) delimiter -> raise Unsafe
          | Some _ | None -> ());
          regex (at + 1) delimiter
      | Some c when c = delimiter -> at + 1
      | Some _ -> regex (at + 1) delimiter
    in
    let rec text at delimiter =
      match at_or_end at with
      | None -> raise Unsafe
      | Some '\\' -> text (at + 2) delimiter
      | Some c when c = delimiter -> at + 1
      | Some _ -> text (at + 1) delimiter
    in
    let rec flagged at = match at_or_end at with Some ('I' | 'M') -> flagged (at + 1) | _ -> at in
    let address at =
      match at_or_end at with
      | Some '0' .. '9' -> (match at_or_end (digits at) with Some '~' -> digits (digits at + 1) | _ -> digits at)
      | Some '$' -> at + 1
      | Some '/' -> flagged (regex (at + 1) '/')
      | Some '\\' -> (match at_or_end (at + 1) with Some ('\n' | '\\') | None -> raise Unsafe | Some delimiter -> flagged (regex (at + 2) delimiter))
      | _ -> at
    in
    let addressed at =
      let at = address at in
      match at_or_end at with Some ',' -> (match at_or_end (at + 1) with Some ('+' | '~') -> digits (at + 2) | _ -> address (at + 1)) | _ -> at
    in
    let rec commands at =
      match at_or_end at with
      | None -> ()
      | Some (' ' | '\t' | '\n' | ';') -> commands (at + 1)
      | Some _ -> (
          let at = blank (addressed at) in
          let at = match at_or_end at with Some '!' -> blank (at + 1) | _ -> at in
          match at_or_end at with
          | Some ('{' | '}' | '=' | 'd' | 'D' | 'g' | 'G' | 'h' | 'H' | 'n' | 'N' | 'p' | 'P' | 'x' | 'z' | 'F') -> commands (at + 1)
          | Some ('l' | 'L' | 'q' | 'Q') -> commands (digits (blank (at + 1)))
          | Some ('a' | 'i' | 'c') ->
              let rec lines at =
                let stop = to_line at in
                match stop < n && stop >= 2 && script.[stop - 2] = '\\' && script.[stop - 1] = '\n' with true -> lines stop | false -> stop
              in
              commands (lines (at + 1))
          | Some ('r' | 'R' | '#') -> commands (to_line (at + 1))
          | Some (':' | 'b' | 't' | 'T' | 'v') -> commands (to_label (at + 1))
          | Some 'y' -> (
              match at_or_end (at + 1) with
              | None | Some ('\n' | '\\') -> raise Unsafe
              | Some delimiter -> commands (text (text (at + 2) delimiter) delimiter))
          | Some 's' -> (
              match at_or_end (at + 1) with
              | None | Some ('\n' | '\\') -> raise Unsafe
              | Some delimiter ->
                  let rec flags at =
                    match at_or_end at with
                    | Some ('g' | 'p' | 'i' | 'I' | 'm' | 'M' | '0' .. '9') -> flags (at + 1)
                    | None | Some (';' | '\n' | '}' | ' ' | '\t') -> commands at
                    | Some _ -> raise Unsafe
                  in
                  flags (text (regex (at + 2) delimiter) delimiter))
          | None | Some _ -> raise Unsafe)
    in
    commands 0
  in
  let sed args =
    let rec read scripts operands = function
      | [] -> (List.rev scripts, List.rev operands)
      | arg :: rest -> (
          match (Derived.Word.read Sed_option.of_json arg, rest) with
          | Some Ends, rest -> (List.rev scripts, List.rev operands @ rest)
          | Some Expression, script :: rest -> read (script :: scripts) operands rest
          | Some (Quiet | Silent | Posix | Debug | Sandbox | Regexp_extended | Separate | Unbuffered | Null_data | Zero_terminated), rest -> read scripts operands rest
          | Some Line_length, _ :: rest -> read scripts operands rest
          | Some (Expression | Line_length), [] -> raise Unsafe
          | None, rest when starts "--expression=" arg -> read (String.sub arg 13 (String.length arg - 13) :: scripts) operands rest
          | None, rest when starts "--line-length=" arg -> read scripts operands rest
          | None, _ when starts "--" arg -> raise Unsafe
          | None, rest when String.length arg > 1 && arg.[0] = '-' ->
              let rec cluster at =
                match at < String.length arg with
                | false -> read scripts operands rest
                | true -> (
                    match arg.[at] with
                    | 'n' | 'r' | 'E' | 's' | 'u' | 'z' -> cluster (at + 1)
                    | 'e' when at + 1 < String.length arg -> read (String.sub arg (at + 1) (String.length arg - at - 1) :: scripts) operands rest
                    | 'e' -> (match rest with script :: rest -> read (script :: scripts) operands rest | [] -> raise Unsafe)
                    | 'l' when at + 1 < String.length arg -> read scripts operands rest
                    | 'l' -> (match rest with _ :: rest -> read scripts operands rest | [] -> raise Unsafe)
                    | _ -> raise Unsafe)
              in
              cluster 1
          | None, rest -> read scripts (arg :: operands) rest)
    in
    match read [] [] args with
    | [], [] -> raise Unsafe
    | [], script :: _ -> sed_script script
    | scripts, _ -> List.iter sed_script scripts
  in
  let awk args =
    let program text =
      let holds needle =
        let size = String.length needle in
        let rec from at = at + size <= String.length text && (String.sub text at size = needle || from (at + 1)) in
        from 0
      in
      match List.exists holds [ "system"; "|"; ">"; "@" ] with true -> raise Unsafe | false -> ()
    in
    let rec read = function
      | "--" :: text :: _ -> program text
      | ("-F" | "-v") :: _ :: rest -> read rest
      | arg :: rest when String.length arg > 2 && (starts "-F" arg || starts "-v" arg) -> read rest
      | arg :: _ when starts "-" arg -> raise Unsafe
      | text :: _ -> program text
      | [] -> raise Unsafe
    in
    read args
  in
  let read_only name args =
    let literals () = List.map (function [ Command.Literal arg ] -> arg | _ -> raise Unsafe) args in
    let reads reader = Program.Reads reader in
    match Derived.Word.read Program.reader_of_json name with
    | Some ((Ls | Cat | Head | Tail | Grep | Wc | Diff | Pwd | Echo | Which | Stat | Jq) as reader) -> reads reader
    | Some Rg ->
        refusing ~short:"" ~long:[ "--pre"; "--hostname-bin" ] (literals ());
        reads Rg
    | Some Sort ->
        refusing ~short:"o" ~long:[ "--output"; "--compress-program" ] (literals ());
        reads Sort
    | Some Tree ->
        refusing ~short:"oR" ~long:[ "--output" ] (literals ());
        reads Tree
    | Some File ->
        refusing ~short:"C" ~long:[ "--compile" ] (literals ());
        reads File
    | Some Uniq -> (
        let rec operands = function
          | [] -> []
          | "--" :: rest -> rest
          | arg :: rest when arg <> "-" && starts "-" arg -> operands rest
          | arg :: rest -> arg :: operands rest
        in
        match operands (literals ()) with _ :: _ :: _ -> raise Unsafe | [] | [ _ ] -> reads Uniq)
    | Some Find -> (
        match List.exists (fun arg -> List.mem arg [ "-exec"; "-execdir"; "-ok"; "-okdir"; "-delete"; "-fprint"; "-fprint0"; "-fprintf"; "-fls" ]) (literals ()) with
        | true -> raise Unsafe
        | false -> reads Find)
    | Some Sed ->
        sed (literals ());
        reads Sed
    | Some Awk ->
        awk (literals ());
        reads Awk
    | None -> (
        match (name, literals ()) with
        | "git", ("--no-pager" :: sub :: rest | sub :: rest) -> (
            match Derived.Word.read Program.Git.of_json sub with
            | Some ((Status | Log | Diff | Show) as git) ->
                refusing ~short:"" ~long:[ "--output"; "--ext-diff"; "--textconv" ] rest;
                Program.Git git
            | Some Branch
              when List.for_all
                     (fun arg -> List.mem arg [ "-a"; "-r"; "-v"; "-vv"; "-l"; "--all"; "--remotes"; "--verbose"; "--list"; "--show-current"; "--no-color"; "--merged"; "--no-merged" ])
                     rest ->
                Program.Git Branch
            | Some Branch | None -> raise Unsafe)
        | _, _ -> raise Unsafe)
  in
  let programs (command : Command.t) =
    List.fold_left
      (fun taken (simple : Command.simple) ->
        match simple with
        | { assigns = []; words = [ Literal name ] :: args; redirects } ->
            List.iter
              (function
                | Command.File { target = Write | Append; word = [ Literal "/dev/null" ]; _ } | File { target = Read; word = [ Literal _ ]; _ } | Dup _ -> ()
                | File _ -> raise Unsafe)
              redirects;
            let program = read_only name args in
            (match List.mem program taken with true -> taken | false -> taken @ [ program ])
        | _ -> raise Unsafe)
      [] (command.first :: List.map snd command.rest)
  in
  match Command.parse text with
  | None -> Exact text
  | Some command -> (
      match programs command with
      | first :: rest -> Programs (first, rest)
      | [] | (exception Unsafe) -> Exact (Command.to_string command))

let covered ~granted call =
  match call with
  | Exact text -> List.find_map (function Exact given when String.equal given text -> Some call | Exact _ | Programs _ -> None) granted
  | Programs (first, rest) -> (
      let given = List.concat_map (function Programs (program, more) -> program :: more | Exact _ -> []) granted in
      match List.for_all (fun program -> List.mem program given) (first :: rest) with true -> Some call | false -> None)

module Github = struct
  type t = Reads | May_change

  type group =
    | Pr [@name "pr"]
    | Issue [@name "issue"]
    | Run [@name "run"]
    | Workflow [@name "workflow"]
    | Release [@name "release"]
    | Repo [@name "repo"]
    | Label [@name "label"]
    | Gist [@name "gist"]
    | Project [@name "project"]
    | Discussion [@name "discussion"]
    | Ruleset [@name "ruleset"]
    | Cache [@name "cache"]
    | Variable [@name "variable"]
    | Search [@name "search"]
    | Api [@name "api"]
  [@@deriving of_json] [@@compact_variants]

  (** What a group of gh does that only reads. *)
  type verb =
    | View [@name "view"]
    | List [@name "list"]
    | Diff [@name "diff"]
    | Checks [@name "checks"]
    | Status [@name "status"]
    | Watch [@name "watch"]
    | Check [@name "check"]
    | Item_list [@name "item-list"]
    | Field_list [@name "field-list"]
    | Code [@name "code"]
    | Commits [@name "commits"]
    | Issues [@name "issues"]
    | Prs [@name "prs"]
    | Repos [@name "repos"]
  [@@deriving of_json] [@@compact_variants]

  (** An option of [gh api] which a request that only reads may take. *)
  type api_option =
    | Method [@name "-X"]
    | Method_named [@name "--method"]
    | Header [@name "-H"]
    | Header_named [@name "--header"]
    | Field [@name "-f"]
    | Field_named [@name "--raw-field"]
    | Jq_filter [@name "-q"]
    | Jq_named [@name "--jq"]
    | Template [@name "-t"]
    | Template_named [@name "--template"]
    | Cache_for [@name "--cache"]
    | Include [@name "-i"]
    | Include_named [@name "--include"]
    | Paginate [@name "--paginate"]
    | Slurp [@name "--slurp"]
    | Silent [@name "--silent"]
  [@@deriving of_json] [@@compact_variants]

  type http = Get [@name "GET"] [@@deriving of_json] [@@compact_variants]

  (** A program that may stand beside gh: it writes nothing and opens no file, only what gh printed. *)
  type beside = Gh [@name "gh"] | Cd [@name "cd"] | Echo [@name "echo"] | Head [@name "head"] | Tail [@name "tail"] | Wc [@name "wc"] | Grep [@name "grep"] | Jq [@name "jq"]
  [@@deriving of_json] [@@compact_variants]

  (** Where output may be thrown away. *)
  type sink = Nowhere [@name "/dev/null"] [@@deriving of_json] [@@compact_variants]

  (** What one simple command of the line is. *)
  type part = Reading | Changing | Harmless | Foreign

  let of_command text =
    let shaped pattern = Re.execp (Re.compile (Re.whole_string (Re.Perl.re ~opts:[ `Dotall ] pattern))) in
    let holds pattern = Re.execp (Re.compile (Re.Perl.re pattern)) in
    let away arg =
      let bare =
        match (shaped "--[a-z-]+=.*" arg, shaped "-R.+" arg) with
        | true, _ ->
            let at = String.index arg '=' + 1 in
            String.sub arg at (String.length arg - at)
        | false, true -> String.sub arg 2 (String.length arg - 2)
        | false, false -> arg
      in
      let github = holds "^(?:https://github\\.com/|git@github\\.com:|github\\.com/)" bare in
      holds "^(?:[A-Za-z+]+://|[^/\\s]+@|[^/\\s]*[.:][^/\\s]*/[^/\\s]+/[^/\\s]+$)" bare && not github
    in
    let all kept literals = match List.for_all kept literals with true -> Harmless | false -> Foreign in
    let rec grep = function
      | [ pattern ] when not (shaped "-.*" pattern) -> Harmless
      | context :: count :: rest when shaped "-[A-Za-z]*[ABCm]" context && (not (shaped "-.*[efrRdD].*" context)) && shaped "[0-9]+" count -> grep rest
      | flags :: rest when shaped "-[A-Za-z]+[0-9]*" flags && not (shaped "-.*(?:[efrRdD].*|[ABCm])" flags) -> grep rest
      | _ -> Foreign
    in
    let api args =
      let rec read ~methods ~fields ~endpoints = function
        | [] -> (
            match (endpoints, methods, fields) with
            | [ endpoint ], methods, fields
              when (not (holds "://" endpoint))
                   && List.for_all (fun given -> Option.is_some (Derived.Word.read http_of_json given)) methods
                   && (fields = [] || methods <> []) ->
                Reading
            | _ -> Changing)
        | arg :: rest when shaped "-.+" arg -> (
            let name, attached =
              match (String.index_opt arg '=', shaped "-[^-].+" arg) with
              | _, true -> (String.sub arg 0 2, Some (String.sub arg 2 (String.length arg - 2)))
              | Some at, false -> (String.sub arg 0 at, Some (String.sub arg (at + 1) (String.length arg - at - 1)))
              | None, false -> (arg, None)
            in
            match (Derived.Word.read api_option_of_json name, attached, rest) with
            | Some (Include | Include_named | Paginate | Slurp | Silent), None, rest -> read ~methods ~fields ~endpoints rest
            | Some option, Some value, rest | Some option, None, value :: rest -> (
                match option with
                | Method | Method_named -> read ~methods:(value :: methods) ~fields ~endpoints rest
                | Field | Field_named -> read ~methods ~fields:(value :: fields) ~endpoints rest
                | Header | Header_named when shaped "[Aa]ccept:.*" value -> read ~methods ~fields ~endpoints rest
                | Jq_filter | Jq_named | Template | Template_named | Cache_for -> read ~methods ~fields ~endpoints rest
                | Header | Header_named | Include | Include_named | Paginate | Slurp | Silent -> Changing)
            | Some _, None, [] | None, _, _ -> Changing)
        | endpoint :: rest -> read ~methods ~fields ~endpoints:(endpoint :: endpoints) rest
      in
      read ~methods:[] ~fields:[] ~endpoints:[] args
    in
    let gh words =
      let literals = List.map (function [ Command.Literal arg ] -> Some arg | _ -> None) words in
      match literals with
      | Some group :: args -> (
          match (Derived.Word.read group_of_json group, List.for_all Option.is_some args, List.filter_map Fun.id args) with
          | None, _, _ -> Foreign
          | Some Api, true, args -> api args
          | Some group, true, verb :: args -> (
              let does = Derived.Word.read verb_of_json verb in
              let opens = match (group, does) with Run, Some List -> holds "^--web" | _ -> holds "^(?:--web|-[A-Za-z]*w)" in
              match (List.exists (fun arg -> opens arg || away arg) args, group, does) with
              | false, Pr, Some (View | List | Diff | Checks | Status)
              | false, Issue, Some (View | List | Status)
              | false, Run, Some (View | List | Watch)
              | false, (Workflow | Release | Repo | Gist | Discussion), Some (View | List)
              | false, Project, Some (View | List | Item_list | Field_list)
              | false, Ruleset, Some (View | List | Check)
              | false, (Label | Cache | Variable), Some List
              | false, Search, Some (Code | Commits | Issues | Prs | Repos) ->
                  Reading
              | _ -> Changing)
          | Some _, _, _ -> Changing)
      | None :: _ | [] -> Foreign
    in
    let part (simple : Command.simple) =
      let quiet =
        List.for_all
          (function Command.Dup _ -> true | File { target = Write | Append; word = [ Literal onto ]; _ } -> Option.is_some (Derived.Word.read sink_of_json onto) | File _ -> false)
          simple.redirects
      in
      match simple with
      | { assigns = []; words = [ Literal program ] :: args; _ } when quiet -> (
          let literals = List.filter_map (function [ Command.Literal arg ] -> Some arg | _ -> None) args in
          match (Derived.Word.read beside_of_json program, List.compare_lengths literals args) with
          | Some Gh, _ -> gh args
          | None, _ -> Foreign
          | Some _, unread when unread <> 0 -> Foreign
          | Some Echo, _ -> Harmless
          | Some Cd, _ -> ( match literals with [ folder ] when not (shaped "-.*" folder) -> Harmless | _ -> Foreign)
          | Some (Head | Tail), _ -> all (shaped "-[A-Za-z]*[+-]?[0-9]*|[+-]?[0-9]+") literals
          | Some Wc, _ -> all (shaped "-[A-Za-z]+") literals
          | Some Grep, _ -> grep literals
          | Some Jq, _ -> (
              match List.partition (shaped "-[rcsSeMCj]+") literals with
              | _, [ filter ] when not (holds "^-|\\b(?:import|include)\\b" filter) -> Harmless
              | _ -> Foreign))
      | _ -> Foreign
    in
    Option.bind (Command.parse text) (fun (command : Command.t) ->
        let parts = List.map part (command.first :: List.map snd command.rest) in
        match (List.mem Foreign parts, List.mem Changing parts, List.mem Reading parts) with
        | true, _, _ | false, false, false -> None
        | false, true, _ -> Some May_change
        | false, false, true -> Some Reads)
end
