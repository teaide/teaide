(** One byte of a line's token: as written, or after a backslash. *)
type element = Plain of char | Escaped of char

(** What a path names: a file, or a directory that owns everything below it. *)
type kind = File | Directory

(** A path asked about: the repository root, or an entry with at least one name. *)
type entry = Root | Entry of { names : string * string list; kind : kind }

let bom = "\xEF\xBB\xBF"

let whitespace = function ' ' | '\t' | '\r' | '\011' | '\012' -> true | _ -> false

module Owner = struct
  (** The three ways GitHub names an owner. *)
  type t = User of string | Team of { org : string; team : string } | Email of string

  (** Why a text is not an owner. *)
  type error = Malformed of string  (** Neither [@name], [@org/team] nor an email address. *)

  let to_string = function User name -> "@" ^ name | Team { org; team } -> "@" ^ org ^ "/" ^ team | Email address -> address

  let of_string text =
    let made chars part = part <> "" && String.for_all chars part in
    let handle = made (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' -> true | _ -> false) in
    let slug = made (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' | '.' -> true | _ -> false) in
    let local =
      made (fun c -> Char.code c > 0x20 && Char.code c <> 0x7f && not (String.contains "\"(),:;<>[]\\#/@" c))
    in
    let label = made (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' -> true | c -> Char.code c >= 0x80) in
    let malformed = Error (`Owner (Malformed text)) in
    match String.split_on_char '@' text with
    | [ ""; name ] -> (
        match String.split_on_char '/' name with
        | [ user ] when handle user -> Ok (User user)
        | [ org; team ] when handle org && slug team -> Ok (Team { org; team })
        | _ -> malformed)
    | [ name; domain ] when local name -> (
        match String.split_on_char '.' domain with
        | _ :: _ :: _ as labels when List.for_all label labels -> Ok (Email text)
        | _ -> malformed)
    | _ -> malformed
end

(** Why GitHub skips a line. *)
type why =
  | Negation  (** The pattern starts with [!]. *)
  | Range  (** The pattern holds a [[...]] character range. *)
  | No_path  (** The pattern is only slashes. *)
  | Dangling_escape  (** The line ends with a lone backslash. *)
  | Bad_owner of Owner.error

module Pattern = struct
  (** One step of a name's glob: a code point, [?] or [*]. *)
  type piece = Char of string | One | Run

  (** One name of the pattern, or [**] across any number of directories. *)
  type segment = Globstar | Pieces of piece list

  (** Where a pattern may match: from the root, or at any depth. *)
  type anchor = Anchored | Floating

  (** What a pattern may name: anything, or only directories (a trailing [/]). *)
  type target = Any_entry | Directory_only

  (** A parsed pattern and its canonical text. *)
  type t = { text : string; segments : segment * segment list; anchor : anchor; target : target }

  let to_string pattern = pattern.text

  let code_points text =
    let rec from at found =
      if at >= String.length text then List.rev found
      else
        let size = Uchar.utf_decode_length (String.get_utf_8_uchar text at) in
        from (at + size) (String.sub text at size :: found)
    in
    from 0 []

  let of_elements elements =
    let text =
      String.concat ""
        (List.map
           (function
             | Plain '#' | Escaped '#' -> "\\#"
             | Escaped (('\\' | '*' | '?' | '[' | ']' | '!') as c) -> "\\" ^ String.make 1 c
             | Plain c | Escaped c when whitespace c -> "\\" ^ String.make 1 c
             | Plain c | Escaped c -> String.make 1 c)
           elements)
    in
    let segment elements =
      match elements with
      | [ Plain '*'; Plain '*' ] -> Globstar
      | _ ->
          let flush literal pieces = List.rev_append (List.map (fun c -> Char c) (code_points (String.concat "" (List.rev literal)))) pieces in
          let literal, pieces =
            List.fold_left
              (fun (literal, pieces) element ->
                match element with
                | Plain '*' -> ([], Run :: flush literal pieces)
                | Plain '?' -> ([], One :: flush literal pieces)
                | Plain c | Escaped c -> (String.make 1 c :: literal, pieces))
              ([], []) elements
          in
          Pieces (List.rev (flush literal pieces))
    in
    let names =
      List.map segment
        (List.fold_left
           (fun names name -> match name with [] -> names | _ -> List.rev name :: names)
           []
           (List.fold_left
              (fun names element ->
                match (element, names) with
                | (Plain '/' | Escaped '/'), _ -> [] :: names
                | _, name :: rest -> (element :: name) :: rest
                | _, [] -> [ [ element ] ])
              [ [] ] elements))
    in
    let trimmed =
      List.fold_left
        (fun kept element -> match (kept, element) with [], (Plain '/' | Escaped '/') -> [] | _ -> element :: kept)
        [] (List.rev elements)
    in
    match (elements, names) with
    | Plain '!' :: _, _ -> Error Negation
    | _ when List.mem (Plain '[') elements -> Error Range
    | _, [] -> Error No_path
    | _, first :: rest ->
        Ok
          {
            text;
            segments = (first, rest);
            anchor = (if List.mem (Plain '/') trimmed || List.mem (Escaped '/') trimmed then Anchored else Floating);
            target = (match List.rev elements with (Plain '/' | Escaped '/') :: _ -> Directory_only | _ -> Any_entry);
          }

  let claims pattern entry =
    let accepts kind = match (pattern.target, kind) with Any_entry, _ | Directory_only, Directory -> true | Directory_only, File -> false in
    let first, rest = pattern.segments in
    let steps = (match pattern.anchor with Floating -> [ Globstar ] | Anchored -> []) @ (first :: rest) in
    match entry with
    | Root -> (
        match (pattern.target, steps, List.rev steps) with
        | Any_entry, Globstar :: _, (Globstar | Pieces [ Run ]) :: before -> List.for_all (fun step -> step = Globstar) before
        | Any_entry, _, _ | Directory_only, _, _ -> false)
    | Entry { names = name, names; kind } ->
        let below = match List.rev steps with Pieces [ Run ] :: _ -> `Children_only | _ -> `Subtree in
        let steps = Array.of_list steps in
        let names = Array.of_list (name :: names) in
        let fits pieces name =
          let glob = Array.of_list pieces and text = Array.of_list (code_points name) in
          let rec only_runs i = i >= Array.length glob || (glob.(i) = Run && only_runs (i + 1)) in
          let rec go i j star =
            if j = Array.length text then only_runs i
            else
              match ((if i < Array.length glob then Some glob.(i) else None), star) with
              | Some One, _ -> go (i + 1) (j + 1) star
              | Some (Char c), _ when c = text.(j) -> go (i + 1) (j + 1) star
              | Some Run, _ -> go (i + 1) j (Some (i, j))
              | (Some (Char _) | None), Some (back, mark) -> go (back + 1) (mark + 1) (Some (back, mark + 1))
              | (Some (Char _) | None), None -> false
          in
          go 0 0 None
        in
        let last = Array.length steps and size = Array.length names in
        let seen = Hashtbl.create 16 in
        let rec go i j =
          match Hashtbl.find_opt seen (i, j) with
          | Some answer -> answer
          | None ->
              let answer =
                if i = last then
                  match (j = size, below) with
                  | true, _ -> accepts kind
                  | false, `Subtree -> accepts Directory
                  | false, `Children_only -> false
                else
                  match steps.(i) with
                  | Globstar when i = last - 1 -> j < size && (go last (j + 1) || go i (j + 1))
                  | Globstar -> go (i + 1) j || (j < size && go i (j + 1))
                  | Pieces pieces -> j < size && fits pieces names.(j) && go (i + 1) (j + 1)
              in
              Hashtbl.add seen (i, j) answer;
              answer
        in
        go 0 0
end

(** A pattern and its owners, none meaning the paths it matches have no owner; [line] is 1-based. *)
type rule = { pattern : Pattern.t; owners : Owner.t list; line : int }

(** A line GitHub skips: its 1-based number, its text and why. *)
type problem = { line : int; text : string; why : why }

(** The rules in file order and the skipped lines. *)
type t = { rules : rule list; problems : problem list }

let rules t = t.rules
let problems t = t.problems

let explain = function
  | Negation -> "negation (!) is not supported"
  | Range -> "character ranges ([...]) are not supported"
  | No_path -> "the pattern names no path"
  | Dangling_escape -> "the line ends with a lone backslash"
  | Bad_owner (Malformed owner) -> "malformed owner `" ^ owner ^ "`: owners are @user, @org/team or an email address"

let parse text =
  let text = if String.starts_with ~prefix:bom text then String.sub text 3 (String.length text - 3) else text in
  let tokens line =
    let size = String.length line in
    let close token tokens = match token with [] -> tokens | _ -> List.rev token :: tokens in
    let rec read at token tokens =
      if at >= size then Ok (List.rev (close token tokens))
      else
        match line.[at] with
        | '\\' when at + 1 >= size -> Error Dangling_escape
        | '\\' -> read (at + 2) (Escaped line.[at + 1] :: token) tokens
        | c when whitespace c -> read (at + 1) [] (close token tokens)
        | '#' when token = [] -> Ok (List.rev (close token tokens))
        | c -> read (at + 1) (Plain c :: token) tokens
    in
    read 0 [] []
  in
  let read number line =
    let owner elements =
      Result.map_error (fun (`Owner error) -> Bad_owner error)
        (Owner.of_string (String.concat "" (List.map (function Plain c | Escaped c -> String.make 1 c) elements)))
    in
    Result.map_error
      (fun why ->
        { line = number; text = (if String.ends_with ~suffix:"\r" line then String.sub line 0 (String.length line - 1) else line); why })
      (let open Result.Syntax in
       let* parts = tokens line in
       match parts with
       | [] -> Ok None
       | pattern :: owners ->
           let* pattern = Pattern.of_elements pattern in
           let+ owners =
             List.fold_right
               (fun elements rest ->
                 let* owner = owner elements in
                 let+ rest = rest in
                 owner :: rest)
               owners (Ok [])
           in
           Some { pattern; owners; line = number })

  in
  let rules, problems =
    List.fold_left
      (fun (rules, problems) (number, line) ->
        match read number line with
        | Ok rule -> (Option.fold ~none:rules ~some:(fun rule -> rule :: rules) rule, problems)
        | Error problem -> (rules, problem :: problems))
      ([], [])
      (List.mapi (fun index line -> (index + 1, line)) (String.split_on_char '\n' text))
  in
  { rules = List.rev rules; problems = List.rev problems }

let to_string t =
  let text =
    String.concat ""
      (List.map (fun rule -> String.concat " " (Pattern.to_string rule.pattern :: List.map Owner.to_string rule.owners) ^ "\n") t.rules)
  in
  if String.starts_with ~prefix:bom text then bom ^ text else text

let owners t path =
  let entry =
    match List.filter (fun name -> name <> "" && name <> ".") (String.split_on_char '/' path) with
    | [] -> Root
    | name :: names -> Entry { names = (name, names); kind = (if String.ends_with ~suffix:"/" path then Directory else File) }
  in
  List.find_opt (fun rule -> Pattern.claims rule.pattern entry) (List.rev t.rules)
