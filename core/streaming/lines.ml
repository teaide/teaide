type t = Pending of string list [@@unboxed]

let empty = Pending []

let fed (Pending pieces) chunk =
  let trimmed line = match String.ends_with ~suffix:"\r" line with true -> String.sub line 0 (String.length line - 1) | false -> line in
  match String.split_on_char '\n' chunk with
  | first :: (_ :: _ as later) ->
      let last = List.nth later (List.length later - 1) in
      let whole = List.filteri (fun index _ -> index < List.length later - 1) later in
      (List.map trimmed (String.concat "" (List.rev (first :: pieces)) :: whole), Pending [ last ])
  | [ _ ] | [] -> ([], Pending (chunk :: pieces))

let rest (Pending pieces) = match String.concat "" (List.rev pieces) with "" -> None | line -> Some line
