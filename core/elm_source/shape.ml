let word case text =
  match (case, String.to_seq text ()) with
  | (`Lower, Seq.Cons ('a' .. 'z', _) | `Upper, Seq.Cons ('A' .. 'Z', _))
    when String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) text ->
      Some text
  | (`Lower | `Upper), _ -> None
