module Repository = struct
  type t = { host : string; owner : string; name : string }

  let word text =
    match text with
    | "" | "." | ".." -> None
    | _ when text.[0] = '-' -> None
    | _ when String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' -> true | _ -> false) text -> Some text
    | _ -> None

  let made ~host ~owner ~name =
    match (word host, word owner, word name) with
    | Some host, Some owner, Some name -> Some { host = String.lowercase_ascii host; owner; name }
    | _ -> None

  let after separator text = Option.map (fun at -> String.sub text (at + 1) (String.length text - at - 1)) (String.index_opt text separator)

  let of_remote address =
    let address = String.trim address in
    let place =
      match List.find_map (fun prefix -> if String.starts_with ~prefix address then Some (String.length prefix) else None) [ "https://"; "http://"; "ssh://"; "git://" ] with
      | Some length -> Some (String.sub address length (String.length address - length))
      | None when String.contains address '/' && String.contains address ':' ->
          Some (String.mapi (fun at each -> if Some at = String.index_opt address ':' then '/' else each) address)
      | None -> None
    in
    Option.bind place (fun place ->
        match List.filter (fun part -> part <> "") (String.split_on_char '/' place) with
        | [ host; owner; name ] ->
            let host = Option.value ~default:host (after '@' host) in
            let host = Option.fold ~none:host ~some:(fun at -> String.sub host 0 at) (String.index_opt host ':') in
            made ~host ~owner ~name:(Option.value ~default:name (Filename.chop_suffix_opt ~suffix:".git" name))
        | _ -> None)

  let same one another =
    let apart one another = Int.abs (String.compare (String.lowercase_ascii one) (String.lowercase_ascii another)) in
    match (apart one.owner another.owner + apart one.name another.name, apart one.host another.host) with
    | 0, 0 -> `Same
    | 0, _ -> `Same_by_alias
    | _ -> `Another

  let path { owner; name; _ } = owner ^ "/" ^ name
  let full t = t.host ^ "/" ^ path t
end

type t = Linked of { repository : Repository.t; number : int } | Numbered of int

let of_string text =
  let trimmed = String.trim text in
  let number digits =
    match digits <> "" && String.length digits < 10 && String.for_all (function '0' .. '9' -> true | _ -> false) digits with
    | true -> ( match int_of_string digits with 0 -> None | number -> Some number)
    | false -> None
  in
  let plain = List.fold_left (fun text prefix -> if String.starts_with ~prefix text then String.sub text (String.length prefix) (String.length text - String.length prefix) else text) trimmed [ "https://"; "http://" ] in
  let until separator text = List.hd (String.split_on_char separator text) in
  let numbered = if String.starts_with ~prefix:"#" trimmed then String.sub trimmed 1 (String.length trimmed - 1) else trimmed in
  Option.to_result ~none:(`Pull_link text)
    (match (number numbered, List.filter (fun part -> part <> "") (String.split_on_char '/' (until '?' (until '#' plain)))) with
    | Some number, _ -> Some (Numbered number)
    | None, host :: owner :: name :: "pull" :: digits :: _ ->
        Option.bind (Repository.made ~host ~owner ~name) (fun repository -> Option.map (fun number -> Linked { repository; number }) (number digits))
    | None, _ -> None)
