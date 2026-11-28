type t = string
type error = Unsafe of string

let parse text =
  if
    text <> ""
    && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '.' | '_' | '/' | '-' -> true | _ -> false) text
    && text.[0] <> '-'
  then Ok text
  else Error (`Remote_home (Unsafe text))

let to_string t = t
