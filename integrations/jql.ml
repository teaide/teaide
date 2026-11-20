(** A JQL query as the demo Jira understands it: clauses joined by AND, OR and NOT, then ORDER BY. *)

type value =
  | Word of string  (** A bare or quoted value. *)
  | Call of string  (** A function such as openSprints(), lowercased without the parentheses. *)
  | Many of value list  (** A parenthesised list for IN. *)
  | Empty  (** EMPTY or NULL. *)

type operator = Equals | Differs | Contains | Lacks | Among | Outside

type t =
  | All
  | Clause of { field : string; operator : operator; value : value }  (** The field is lowercased. *)
  | Both of t * t
  | Either of t * t
  | Negated of t

type direction = Ascending | Descending

(** Why a query does not parse: the token where it stopped, or the end. *)
type error = Unexpected of string | Ended

type token = Text of string | Quoted of string | Symbol of string

let parse query =
  let tokens =
    let n = String.length query in
    let word c = not (List.mem c [ ' '; '\t'; '\n'; '('; ')'; ','; '='; '!'; '~'; '"'; '\''; '<'; '>' ]) in
    let rec go i acc =
      if i >= n then List.rev acc
      else
        match query.[i] with
        | ' ' | '\t' | '\n' -> go (i + 1) acc
        | ('"' | '\'') as quote ->
            let close = Option.value ~default:n (String.index_from_opt query (i + 1) quote) in
            go (close + 1) (Quoted (String.sub query (i + 1) (close - i - 1)) :: acc)
        | '!' when i + 1 < n && (query.[i + 1] = '=' || query.[i + 1] = '~') -> go (i + 2) (Symbol (String.sub query i 2) :: acc)
        | ('>' | '<') when i + 1 < n && query.[i + 1] = '=' -> go (i + 2) (Symbol (String.sub query i 2) :: acc)
        | c when not (word c) -> go (i + 1) (Symbol (String.make 1 c) :: acc)
        | _ ->
            let rec stop j = if j < n && word query.[j] then stop (j + 1) else j in
            let j = stop i in
            go j (Text (String.sub query i (j - i)) :: acc)
    in
    go 0 [] in
  let keyword token name = match token with Text text -> String.uppercase_ascii text = name | Quoted _ | Symbol _ -> false in
  let shown = function Text text | Quoted text | Symbol text -> text in
  let fail = function [] -> Error Ended | token :: _ -> Error (Unexpected (shown token)) in
  let ( let* ) = Result.bind in
  let rec single = function
    | Symbol "(" :: rest ->
        let rec items acc rest =
          let* item, rest = single rest in
          match rest with
          | Symbol "," :: rest -> items (item :: acc) rest
          | Symbol ")" :: rest -> Ok (Many (List.rev (item :: acc)), rest)
          | rest -> fail rest
        in
        items [] rest
    | Text text :: Symbol "(" :: Symbol ")" :: rest -> Ok (Call (String.lowercase_ascii text), rest)
    | (Text _ as token) :: rest when keyword token "EMPTY" || keyword token "NULL" -> Ok (Empty, rest)
    | (Text text | Quoted text) :: rest -> Ok (Word text, rest)
    | rest -> fail rest
  in
  let clause field rest =
    let field = String.lowercase_ascii field in
    let make operator rest = Result.map (fun (value, rest) -> (Clause { field; operator; value }, rest)) (single rest) in
    match rest with
    | Symbol "=" :: rest -> make Equals rest
    | Symbol "!=" :: rest -> make Differs rest
    | Symbol "~" :: rest -> make Contains rest
    | Symbol "!~" :: rest -> make Lacks rest
    | token :: next :: rest when keyword token "NOT" && keyword next "IN" -> make Outside rest
    | token :: rest when keyword token "IN" -> make Among rest
    | token :: next :: rest when keyword token "IS" && keyword next "NOT" -> make Differs rest
    | token :: rest when keyword token "IS" -> make Equals rest
    | rest -> fail rest
  in
  let rec either rest =
    let* left, rest = both rest in
    match rest with token :: rest when keyword token "OR" -> Result.map (fun (right, rest) -> (Either (left, right), rest)) (either rest) | _ -> Ok (left, rest)
  and both rest =
    let* left, rest = negated rest in
    match rest with token :: rest when keyword token "AND" -> Result.map (fun (right, rest) -> (Both (left, right), rest)) (both rest) | _ -> Ok (left, rest)
  and negated = function
    | token :: rest when keyword token "NOT" -> Result.map (fun (inner, rest) -> (Negated inner, rest)) (negated rest)
    | Symbol "(" :: rest -> (
        let* inner, rest = either rest in
        match rest with Symbol ")" :: rest -> Ok (inner, rest) | rest -> fail rest)
    | (Text field | Quoted field) :: rest -> clause field rest
    | rest -> fail rest
  in
  let rec order acc = function
    | [] -> Ok (List.rev acc)
    | (Text field | Quoted field) :: rest -> (
        let field = String.lowercase_ascii field in
        let direction, rest =
          match rest with
          | token :: rest when keyword token "DESC" -> (Descending, rest)
          | token :: rest when keyword token "ASC" -> (Ascending, rest)
          | rest -> (Ascending, rest)
        in
        match rest with Symbol "," :: rest -> order ((field, direction) :: acc) rest | [] -> Ok (List.rev ((field, direction) :: acc)) | rest -> fail rest)
    | rest -> fail rest
  in
  let ordered = function
    | token :: next :: rest when keyword token "ORDER" && keyword next "BY" -> order [] rest
    | [] -> Ok []
    | rest -> fail rest
  in
  match tokens with
  | [] -> Ok (All, [])
  | token :: next :: rest when keyword token "ORDER" && keyword next "BY" -> Result.map (fun order -> (All, order)) (order [] rest)
  | all ->
      let* query, rest = either all in
      Result.map (fun order -> (query, order)) (ordered rest)

let rec holds ~values ~calls query =
  let same a b = String.lowercase_ascii a = String.lowercase_ascii b in
  let contains text part =
    let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
    let n = String.length part in
    let rec at i = i + n <= String.length text && (String.sub text i n = part || at (i + 1)) in
    at 0
  in
  let rec matches field value =
    match value with
    | Word word -> List.exists (same word) (values field)
    | Call name -> List.exists (fun named -> List.exists (same named) (values field)) (calls name)
    | Many items -> List.exists (matches field) items
    | Empty -> values field = []
  in
  match query with
  | All -> true
  | Both (left, right) -> holds ~values ~calls left && holds ~values ~calls right
  | Either (left, right) -> holds ~values ~calls left || holds ~values ~calls right
  | Negated inner -> not (holds ~values ~calls inner)
  | Clause { field; operator = Equals | Among; value } -> matches field value
  | Clause { field; operator = Differs | Outside; value } -> not (matches field value)
  | Clause { field; operator = Contains; value = Word word } -> List.exists (fun text -> contains text word) (values field)
  | Clause { field; operator = Lacks; value = Word word } -> not (List.exists (fun text -> contains text word) (values field))
  | Clause { operator = Contains | Lacks; _ } -> false
