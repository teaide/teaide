type t = { name : string; value : string }
type error = Unsafe of string

let parse ~name ~value =
  if
    name <> ""
    && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '_' | '0' .. '9' -> true | _ -> false) name
    && (match name.[0] with '0' .. '9' -> false | _ -> true)
    && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '.' | '_' | '/' | ':' | '@' | '%' | '+' | '=' | ',' | '-' -> true | _ -> false) value
  then Ok { name; value }
  else Error (`Remote_variable (Unsafe (name ^ "=" ^ value)))

let of_assignment text =
  match String.index_opt text '=' with
  | Some at -> parse ~name:(String.sub text 0 at) ~value:(String.sub text (at + 1) (String.length text - at - 1))
  | None -> Error (`Remote_variable (Unsafe text))

let name t = t.name
let value t = t.value
