type error = Unclosed of int | Unexpected of int | Unknown_alias of string

let json_of_error = function
  | Unclosed line -> `Assoc [ ("error", `String "unclosed"); ("line", `Int line) ]
  | Unexpected line -> `Assoc [ ("error", `String "unexpected"); ("line", `Int line) ]
  | Unknown_alias name -> `Assoc [ ("error", `String "unknown_alias"); ("alias", `String name) ]

let parse text =
  let exception Stopped of error in
  let exception Short in
  let lines =
    Array.of_list
      (List.map
         (fun line -> if String.ends_with ~suffix:"\r" line then String.sub line 0 (String.length line - 1) else line)
         (String.split_on_char '\n' text))
  in
  let total = Array.length lines in
  let indent line =
    let rec go i = if i < String.length line && line.[i] = ' ' then go (i + 1) else i in
    go 0
  in
  let from i line = String.sub line i (String.length line - i) in
  let spaces s i =
    let rec go i = if i < String.length s && (s.[i] = ' ' || s.[i] = '\t') then go (i + 1) else i in
    go i
  in
  let whitespace line = spaces line 0 = String.length line in
  let silent line =
    let at = spaces line 0 in
    at = String.length line || line.[at] = '#'
  in
  let marker word line = line = word || String.starts_with ~prefix:(word ^ " ") line in
  let first =
    let rec go i = if i < total && (silent lines.(i) || String.starts_with ~prefix:"%" lines.(i)) then go (i + 1) else i in
    go 0
  in
  let start = if first < total && marker "---" lines.(first) then first + 1 else first in
  let limit =
    let rec go i = if i < total && not (marker "---" lines.(i) || marker "..." lines.(i)) then go (i + 1) else i in
    go start
  in
  let pos = ref start in
  let anchors = Hashtbl.create 8 in
  let fail error = raise (Stopped error) in
  let skip () = while !pos < limit && silent lines.(!pos) do incr pos done in
  let item rest = rest = "-" || String.starts_with ~prefix:"- " rest || String.starts_with ~prefix:"-\t" rest in
  let uncommented s =
    let n = String.length s in
    let rec go i =
      if i >= n then s else if s.[i] = '#' && (i = 0 || s.[i - 1] = ' ' || s.[i - 1] = '\t') then String.sub s 0 i else go (i + 1)
    in
    String.trim (go 0)
  in
  let resolved s =
    let n = String.length s in
    let digits i =
      let rec go j = if j < n && s.[j] >= '0' && s.[j] <= '9' then go (j + 1) else j in
      go i
    in
    let signed i = if i < n && (s.[i] = '-' || s.[i] = '+') then i + 1 else i in
    let whole =
      let i = signed 0 in
      let j = digits i in
      j > i && j = n
    in
    let fraction =
      let i = signed 0 in
      let j = digits i in
      let k, counted = if j < n && s.[j] = '.' then (digits (j + 1), digits (j + 1) - (j + 1) + (j - i)) else (j, j - i) in
      let ending = if k < n && (s.[k] = 'e' || s.[k] = 'E') then (let e = signed (k + 1) in if digits e > e then digits e else -1) else k in
      counted > 0 && ending = n
    in
    match s with
    | "" | "~" | "null" | "Null" | "NULL" -> `Null
    | "true" | "True" | "TRUE" -> `Bool true
    | "false" | "False" | "FALSE" -> `Bool false
    | _ when whole -> (
        let unsigned = if s.[0] = '+' then String.sub s 1 (n - 1) else s in
        match int_of_string_opt unsigned with Some number -> `Int number | None -> `Intlit unsigned)
    | _ when fraction -> Option.fold ~none:(`String s) ~some:(fun number -> `Float number) (float_of_string_opt s)
    | _ -> `String s
  in
  let unquote s i quote =
    let n = String.length s in
    let buffer = Buffer.create 64 in
    let trimmed () =
      let contents = Buffer.contents buffer in
      let rec last j = if j > 0 && (contents.[j - 1] = ' ' || contents.[j - 1] = '\t') then last (j - 1) else j in
      Buffer.truncate buffer (last (String.length contents))
    in
    let hex at width =
      if at + width > n then raise Short
      else Option.value ~default:0xFFFD (int_of_string_opt ("0x" ^ String.sub s at width))
    in
    let code point = Buffer.add_utf_8_uchar buffer (if Uchar.is_valid point then Uchar.of_int point else Uchar.rep) in
    let rec folded j breaks =
      let j = spaces s j in
      if j < n && s.[j] = '\n' then folded (j + 1) (breaks + 1)
      else begin
        Buffer.add_string buffer (if breaks = 1 then " " else String.make (breaks - 1) '\n');
        scan j
      end
    and scan j =
      if j >= n then raise Short
      else
        match s.[j] with
        | '\'' when quote = '\'' && j + 1 < n && s.[j + 1] = '\'' ->
            Buffer.add_char buffer '\'';
            scan (j + 2)
        | c when c = quote -> (Buffer.contents buffer, j + 1)
        | '\n' ->
            trimmed ();
            folded (j + 1) 1
        | '\\' when quote = '"' -> (
            if j + 1 >= n then raise Short
            else
              let simple text =
                Buffer.add_string buffer text;
                scan (j + 2)
              in
              match s.[j + 1] with
              | '\n' -> scan (spaces s (j + 2))
              | '0' -> simple "\000"
              | 'a' -> simple "\007"
              | 'b' -> simple "\b"
              | 't' | '\t' -> simple "\t"
              | 'n' -> simple "\n"
              | 'v' -> simple "\011"
              | 'f' -> simple "\012"
              | 'r' -> simple "\r"
              | 'e' -> simple "\027"
              | 'N' -> simple "\xc2\x85"
              | '_' -> simple "\xc2\xa0"
              | 'L' -> simple "\xe2\x80\xa8"
              | 'P' -> simple "\xe2\x80\xa9"
              | 'x' ->
                  code (hex (j + 2) 2);
                  scan (j + 4)
              | 'u' ->
                  let high = hex (j + 2) 4 in
                  if high >= 0xD800 && high <= 0xDBFF && j + 11 < n && s.[j + 6] = '\\' && s.[j + 7] = 'u' then begin
                    let low = hex (j + 8) 4 in
                    code (0x10000 + ((high - 0xD800) lsl 10) + (low - 0xDC00));
                    scan (j + 12)
                  end
                  else begin
                    code high;
                    scan (j + 6)
                  end
              | 'U' ->
                  code (hex (j + 2) 8);
                  scan (j + 10)
              | other -> simple (String.make 1 other))
        | c ->
            Buffer.add_char buffer c;
            scan (j + 1)
    in
    scan (i + 1)
  in
  let gathered joint read text =
    let opened = !pos in
    let rec go text =
      match read text with
      | result -> result
      | exception Short ->
          if !pos >= limit then fail (Unclosed opened)
          else begin
            let next = lines.(!pos) in
            incr pos;
            go (text ^ joint ^ next)
          end
    in
    go text
  in
  let alias name = match Hashtbl.find_opt anchors name with Some value -> value | None -> fail (Unknown_alias name) in
  let flow text =
    let read s =
      let n = String.length s in
      let rec value i =
        let i = spaces s i in
        if i >= n then raise Short
        else
          match s.[i] with
          | '[' -> listed (i + 1) []
          | '{' -> mapped (i + 1) []
          | ('"' | '\'') as quote ->
              let text, j = unquote s i quote in
              (`String text, j)
          | '*' ->
              let j = plain_end i ~key:false in
              (alias (String.trim (String.sub s (i + 1) (j - i - 1))), j)
          | _ ->
              let j = plain_end i ~key:false in
              (resolved (String.trim (String.sub s i (j - i))), j)
      and plain_end i ~key =
        let rec go j =
          if j >= n then j
          else
            match s.[j] with
            | ',' | ']' | '}' -> j
            | ':' when key && (j + 1 >= n || s.[j + 1] = ' ' || s.[j + 1] = ',' || s.[j + 1] = '}') -> j
            | _ -> go (j + 1)
        in
        go i
      and listed i acc =
        let i = spaces s i in
        if i >= n then raise Short
        else if s.[i] = ']' then (`List (List.rev acc), i + 1)
        else
          let item, j = value i in
          let j = spaces s j in
          if j >= n then raise Short
          else
            match s.[j] with
            | ',' -> listed (j + 1) (item :: acc)
            | ']' -> (`List (List.rev (item :: acc)), j + 1)
            | _ -> fail (Unexpected !pos)
      and mapped i acc =
        let i = spaces s i in
        if i >= n then raise Short
        else if s.[i] = '}' then (`Assoc (List.rev acc), i + 1)
        else
          let key, j =
            match s.[i] with
            | ('"' | '\'') as quote -> unquote s i quote
            | _ ->
                let j = plain_end i ~key:true in
                (String.trim (String.sub s i (j - i)), j)
          in
          let j = spaces s j in
          if j >= n then raise Short
          else
            let field, k = if s.[j] = ':' then value (j + 1) else (`Null, j) in
            let k = spaces s k in
            if k >= n then raise Short
            else
              match s.[k] with
              | ',' -> mapped (k + 1) ((key, field) :: acc)
              | '}' -> (`Assoc (List.rev ((key, field) :: acc)), k + 1)
              | _ -> fail (Unexpected !pos)
      in
      fst (value 0)
    in
    gathered " " read text
  in
  let quoted text = fst (gathered "\n" (fun text -> unquote text 0 text.[0]) text) in
  let plain ~parent first =
    let commented text = String.length (uncommented text) < String.length (String.trim text) in
    let rec more parts =
      let rec blanks j = if j < limit && whitespace lines.(j) then blanks (j + 1) else j in
      let j = blanks !pos in
      if j < limit && indent lines.(j) > parent && lines.(j).[indent lines.(j)] <> '#' then begin
        let joint = if j = !pos then " " else String.make (j - !pos) '\n' in
        let line = from (indent lines.(j)) lines.(j) in
        pos := j + 1;
        let joined = uncommented line :: joint :: parts in
        if commented line then joined else more joined
      end
      else parts
    in
    if commented first then resolved (uncommented first)
    else
      match more [ uncommented first ] with
      | [ single ] -> resolved single
      | parts -> `String (String.concat "" (List.rev parts))
  in
  let literal ~parent header =
    let indicators = String.sub header 1 (String.length (uncommented header) - 1) in
    let chomp = if String.contains indicators '-' then `Strip else if String.contains indicators '+' then `Keep else `Clip in
    let explicit =
      List.find_map
        (fun c -> if c >= '1' && c <= '9' then Some (Char.code c - Char.code '0') else None)
        (List.of_seq (String.to_seq indicators))
    in
    let base =
      Option.fold
        ~none:
          (let rec go j = if j < limit && whitespace lines.(j) then go (j + 1) else j in
           let j = go !pos in
           if j < limit && indent lines.(j) > parent then Some (indent lines.(j)) else None)
        ~some:(fun step -> Some (max 0 parent + step))
        explicit
    in
    let body =
      Option.fold ~none:[]
        ~some:(fun base ->
          let rec take acc =
            if !pos >= limit then acc
            else
              let line = lines.(!pos) in
              if whitespace line then begin
                incr pos;
                take ((if String.length line > base then from base line else "") :: acc)
              end
              else if indent line >= base then begin
                incr pos;
                take (from base line :: acc)
              end
              else acc
          in
          take [])
        base
    in
    let rec drop count = function "" :: rest -> drop (count + 1) rest | rest -> (count, rest) in
    let blank, content = drop 0 body in
    let content = List.rev content in
    let text =
      match header.[0] with
      | '|' -> String.concat "\n" content
      | _ ->
          let buffer = Buffer.create 256 in
          let more line = String.length line > 0 && (line.[0] = ' ' || line.[0] = '\t') in
          ignore
            (List.fold_left
               (fun (previous, empties) line ->
                 match (line, previous) with
                 | "", _ -> (previous, empties + 1)
                 | _, `Start ->
                     Buffer.add_string buffer (String.make empties '\n');
                     Buffer.add_string buffer line;
                     ((if more line then `More else `Normal), 0)
                 | _, `Normal when not (more line) ->
                     Buffer.add_string buffer (if empties = 0 then " " else String.make empties '\n');
                     Buffer.add_string buffer line;
                     (`Normal, 0)
                 | _, (`Normal | `More) ->
                     Buffer.add_string buffer (String.make (empties + 1) '\n');
                     Buffer.add_string buffer line;
                     ((if more line then `More else `Normal), 0))
               (`Start, 0) content);
          Buffer.contents buffer
    in
    `String
      (match (content, chomp) with
      | [], `Keep -> String.make blank '\n'
      | [], (`Clip | `Strip) -> ""
      | _ :: _, `Strip -> text
      | _ :: _, `Clip -> text ^ "\n"
      | _ :: _, `Keep -> text ^ String.make (blank + 1) '\n')
  in
  let rec properties text =
    if text <> "" && (text.[0] = '&' || text.[0] = '!') then begin
      let n = String.length text in
      let rec word i = if i < n && text.[i] <> ' ' && text.[i] <> '\t' then word (i + 1) else i in
      let j = word 1 in
      let anchor, rest = properties (String.trim (from j text)) in
      ((if text.[0] = '&' then Some (String.sub text 1 (j - 1)) else anchor), rest)
    end
    else (None, text)
  in
  let split rest =
    let n = String.length rest in
    let separated j =
      let j = spaces rest j in
      if j < n && rest.[j] = ':' && (j + 1 = n || rest.[j + 1] = ' ' || rest.[j + 1] = '\t') then Some (String.trim (from (j + 1) rest))
      else None
    in
    if n = 0 then None
    else
      match rest.[0] with
      | ('"' | '\'') as quote -> (
          match unquote rest 0 quote with
          | exception Short -> None
          | key, j -> Option.map (fun after -> (key, after)) (separated j))
      | '[' | '{' | '#' | '&' | '*' | '!' | '|' | '>' | '%' | '@' | '`' | '?' -> None
      | _ ->
          let rec find i =
            if i >= n then None
            else if rest.[i] = '#' && (rest.[i - 1] = ' ' || rest.[i - 1] = '\t') then None
            else if rest.[i] = ':' && (i + 1 = n || rest.[i + 1] = ' ' || rest.[i + 1] = '\t') then Some i
            else find (i + 1)
          in
          Option.map (fun i -> (String.trim (String.sub rest 0 i), String.trim (from (i + 1) rest))) (find 1)
  in
  let merged fields =
    List.fold_left
      (fun kept (key, value) ->
        match (key, value) with
        | "<<", (`Assoc _ | `List _) ->
            let sources = match value with `List sources -> sources | other -> [ other ] in
            List.fold_left
              (fun kept source ->
                match source with
                | `Assoc inherited -> kept @ List.filter (fun (name, _) -> not (List.mem_assoc name kept)) inherited
                | _ -> kept)
              kept sources
        | _ -> List.filter (fun (name, _) -> name <> key) kept @ [ (key, value) ])
      [] fields
  in
  let rec block parent =
    skip ();
    if !pos < limit && indent lines.(!pos) > parent then node ~parent (indent lines.(!pos)) else `Null
  and node ~parent column =
    let rest = from column lines.(!pos) in
    if item rest then sequence column
    else
      match split rest with
      | Some _ -> mapping column
      | None ->
          incr pos;
          let anchor, text = properties rest in
          named anchor (if text = "" || text.[0] = '#' then block parent else inline ~parent text)
  and named anchor value =
    Option.iter (fun name -> Hashtbl.replace anchors name value) anchor;
    value
  and inline ~parent text =
    match text.[0] with
    | '|' | '>' -> literal ~parent text
    | '*' -> alias (uncommented (from 1 text))
    | '[' | '{' -> flow text
    | '"' | '\'' -> `String (quoted text)
    | _ -> plain ~parent text
  and mapping column =
    let rec entries acc =
      skip ();
      if !pos < limit && indent lines.(!pos) = column then begin
        let rest = from column lines.(!pos) in
        if item rest then fail (Unexpected (!pos + 1));
        match split rest with
        | None -> fail (Unexpected (!pos + 1))
        | Some (key, after) ->
            incr pos;
            let anchor, after = properties after in
            let value =
              if after = "" || after.[0] = '#' then begin
                skip ();
                if !pos < limit && indent lines.(!pos) = column && item (from column lines.(!pos)) then sequence column
                else block column
              end
              else inline ~parent:column after
            in
            entries ((key, named anchor value) :: acc)
      end
      else `Assoc (merged (List.rev acc))
    in
    entries []
  and sequence column =
    let rec items acc =
      skip ();
      if !pos < limit && indent lines.(!pos) = column && item (from column lines.(!pos)) then begin
        lines.(!pos) <- String.mapi (fun i c -> if i = column then ' ' else c) lines.(!pos);
        let value = block column in
        items (value :: acc)
      end
      else `List (List.rev acc)
    in
    items []
  in
  match
    let document = block (-1) in
    skip ();
    if !pos < limit then fail (Unexpected (!pos + 1)) else document
  with
  | document -> Ok document
  | exception Stopped error -> Error (`Yaml error)
  | exception Short -> Error (`Yaml (Unclosed !pos))
