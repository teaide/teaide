type t = { name : Apps.App.Name.t; starter : Apps.Starter.t }

let read text =
  let bare word =
    let edge = function '"' | '\'' | '.' | ',' | '!' | '?' | ':' | ';' | '`' -> true | _ -> false in
    let rec from i = if i < String.length word && edge word.[i] then from (i + 1) else i in
    let rec upto j = if j > 0 && edge word.[j - 1] then upto (j - 1) else j in
    let first = from 0 in
    String.lowercase_ascii (String.sub word first (max 0 (upto (String.length word) - first)))
  in
  let words =
    List.filter (fun word -> word <> "")
      (List.map bare (String.split_on_char ' ' (String.map (function '\n' | '\t' | '\r' -> ' ' | other -> other) text)))
  in
  let rec opening = function
    | ("please" | "make" | "create" | "start" | "add" | "build" | "me" | "a" | "an" | "пожалуйста" | "создай" | "Создай" | "сделай" | "Сделай")
      :: rest ->
        opening rest
    | rest -> rest
  in
  let named = function
    | ("called" | "named") :: rest | "под" :: "названием" :: rest | "с" :: "именем" :: rest | "называется" :: rest -> rest
    | rest -> rest
  in
  let asked =
    match opening words with
    | "new" :: "app" :: rest | ("новое" | "Новое") :: "приложение" :: rest -> Some (Apps.Starter.View, named rest)
    | "new" :: kind :: "app" :: rest -> Option.map (fun starter -> (starter, named rest)) (Apps.Starter.of_string kind)
    | _ -> None
  in
  Option.bind asked (fun (starter, rest) ->
      Option.map (fun name -> { name; starter }) (Apps.App.Name.of_string (String.concat "-" rest)))
