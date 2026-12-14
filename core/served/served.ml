let address line =
  let after prefix text =
    if String.starts_with ~prefix text then Some (String.sub text (String.length prefix) (String.length text - String.length prefix)) else None
  in
  let rec trimmed token =
    let n = String.length token in
    if n = 0 then token
    else if String.contains "(<\"'" token.[0] then trimmed (String.sub token 1 (n - 1))
    else if String.contains ")>\"'.,;" token.[n - 1] then trimmed (String.sub token 0 (n - 1))
    else token
  in
  let located scheme rest =
    List.find_map
      (fun (host, shown) ->
        Option.bind (after (host ^ ":") rest) (fun tail ->
            let rec digits i = if i < String.length tail && tail.[i] >= '0' && tail.[i] <= '9' then digits (i + 1) else i in
            let port = digits 0 in
            let path = String.sub tail port (String.length tail - port) in
            match (port, path) with
            | 0, _ -> None
            | _, "" -> Some (Printf.sprintf "%s://%s:%s/" scheme shown (String.sub tail 0 port))
            | _, _ when String.contains "/?#" path.[0] -> Some (Printf.sprintf "%s://%s:%s%s" scheme shown (String.sub tail 0 port) path)
            | _, _ -> None))
      [ ("localhost", "localhost"); ("127.0.0.1", "127.0.0.1"); ("0.0.0.0", "localhost"); ("[::]", "localhost"); ("[::1]", "localhost") ]
  in
  let rec scan labelled tokens =
    match tokens with
    | [] -> None
    | token :: rest -> (
        let token = trimmed token in
        let found =
          match (List.find_map (fun scheme -> Option.map (fun tail -> (scheme, tail)) (after (scheme ^ "://") token)) [ "http"; "https" ], labelled) with
          | Some (scheme, tail), _ -> located scheme tail
          | None, `Labelled -> located "http" token
          | None, `Unlabelled -> None
        in
        match found with Some _ -> found | None -> scan (if String.lowercase_ascii token = "local:" then `Labelled else `Unlabelled) rest)
  in
  scan `Unlabelled (List.filter (fun token -> token <> "") (String.split_on_char ' ' (String.map (function '\t' -> ' ' | c -> c) line)))
