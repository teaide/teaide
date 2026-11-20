(** A route a Dream router declares: its method, its full path with the prefixes of the scopes around it, and where. *)
type route = { meth : string; path : string; line : int; column : int; handler : string }

(** A [Dream.scope] whose prefix is read, waiting for its middleware list and then its routes. *)
type pending = Middlewares of string | Routes of string

let joined prefix path =
  match (String.ends_with ~suffix:"/" prefix, String.starts_with ~prefix:"/" path) with
  | true, true -> prefix ^ String.sub path 1 (String.length path - 1)
  | _ -> prefix ^ path

let routes text =
  let verbs = [ "get"; "post"; "put"; "delete"; "head"; "connect"; "options"; "trace"; "patch"; "any" ] in
  let length = String.length text in
  let lines = Array.make (length + 1) 1 and columns = Array.make (length + 1) 1 in
  String.iteri
    (fun i c ->
      lines.(i + 1) <- (if c = '\n' then lines.(i) + 1 else lines.(i));
      columns.(i + 1) <- (if c = '\n' then 1 else columns.(i) + 1))
    text;
  let rec comment i depth =
    if i + 1 >= length then length
    else
      match (text.[i], text.[i + 1]) with
      | '(', '*' -> comment (i + 2) (depth + 1)
      | '*', ')' -> if depth = 1 then i + 2 else comment (i + 2) (depth - 1)
      | _ -> comment (i + 1) depth
  in
  let string_end i =
    let rec go j = if j >= length then length else match text.[j] with '\\' -> go (j + 2) | '"' -> j + 1 | _ -> go (j + 1) in
    go (i + 1)
  in
  let quoted_end i =
    let rec id j = if j < length && (match text.[j] with 'a' .. 'z' | '_' -> true | _ -> false) then id (j + 1) else j in
    let bar = id (i + 1) in
    if bar < length && text.[bar] = '|' then
      let close = "|" ^ String.sub text (i + 1) (bar - i - 1) ^ "}" in
      match Str.search_forward (Str.regexp_string close) text bar with
      | found -> Some (found + String.length close)
      | exception Not_found -> Some length
    else None
  in
  let literal i =
    let finish = string_end i in
    match Scanf.unescaped (String.sub text (i + 1) (max 0 (finish - i - 2))) with
    | value -> (value, finish)
    | exception (Scanf.Scan_failure _ | Failure _ | End_of_file) -> (String.sub text (i + 1) (max 0 (finish - i - 2)), finish)
  in
  let rec blank i =
    if i + 1 < length && text.[i] = '(' && text.[i + 1] = '*' then blank (comment (i + 2) 1)
    else if i < length && String.contains " \t\r\n" text.[i] then blank (i + 1)
    else i
  in
  let word_at i word =
    let size = String.length word in
    i + size <= length
    && String.sub text i size = word
    && (i = 0 || not (match text.[i - 1] with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' | '.' -> true | _ -> false))
    && (i + size = length || not (match text.[i + size] with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true | _ -> false))
  in
  let rec rest_of_line i =
    let finish = Option.value ~default:length (String.index_from_opt text i '\n') in
    let said = String.trim (String.sub text i (finish - i)) in
    if said = "" && finish < length then rest_of_line (finish + 1)
    else if String.ends_with ~suffix:"->" said && finish < length then said ^ " " ^ rest_of_line (finish + 1)
    else if String.ends_with ~suffix:";" said then String.trim (String.sub said 0 (String.length said - 1))
    else said
  in
  let rec scan i stack pending found =
    let prefix = match stack with inner :: _ -> inner | [] -> "" in
    if i >= length then List.rev found
    else
      match text.[i] with
      | '(' when i + 1 < length && text.[i + 1] = '*' -> scan (comment (i + 2) 1) stack pending found
      | '"' -> scan (string_end i) stack pending found
      | '{' -> scan (Option.value ~default:(i + 1) (quoted_end i)) stack pending found
      | '\'' when i + 2 < length && text.[i + 2] = '\'' -> scan (i + 3) stack pending found
      | '\'' when i + 1 < length && text.[i + 1] = '\\' ->
          scan (Option.fold ~none:length ~some:succ (String.index_from_opt text (i + 2) '\'')) stack pending found
      | '[' -> (
          match pending with
          | Some (Middlewares scope) -> scan (i + 1) (prefix :: stack) (Some (Routes scope)) found
          | Some (Routes scope) -> scan (i + 1) (joined prefix scope :: stack) None found
          | None -> scan (i + 1) (prefix :: stack) None found)
      | ']' -> scan (i + 1) (match stack with _ :: outer -> outer | [] -> []) pending found
      | 'D' when word_at i "Dream.scope" -> (
          let after = blank (i + String.length "Dream.scope") in
          if after < length && text.[after] = '"' then
            let scope, next = literal after in
            scan next stack (Some (Middlewares scope)) found
          else scan (i + 1) stack pending found)
      | 'D' -> (
          match List.find_opt (fun verb -> word_at i ("Dream." ^ verb)) verbs with
          | None -> scan (i + 1) stack pending found
          | Some verb -> (
              let after = blank (i + String.length ("Dream." ^ verb)) in
              if after < length && text.[after] = '"' then
                  let path, next = literal after in
                  scan next stack pending
                    ({
                       meth = String.uppercase_ascii verb;
                       path = joined prefix path;
                       line = lines.(i);
                       column = columns.(i);
                       handler = rest_of_line next;
                     }
                    :: found)
              else scan (i + 1) stack pending found))
      | _ -> scan (i + 1) stack pending found
  in
  scan 0 [] None []

let needle path =
  let rec static = function
    | [] -> []
    | part :: _ when String.starts_with ~prefix:":" part || String.starts_with ~prefix:"*" part -> [ "" ]
    | part :: rest -> part :: static rest
  in
  match String.concat "/" (static (String.split_on_char '/' path)) with "" | "/" -> None | found -> Some found
