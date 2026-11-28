type t = { words : string list; text : string }

type error = Empty | Metacharacter of char | Unterminated_quote | Leaves_folder of string

let metacharacters = [ ';'; '&'; '|'; '<'; '>'; '$'; '`'; '\\'; '('; ')'; '{'; '}'; '['; ']'; '*'; '?'; '~'; '!'; '#'; '\n'; '\r'; '\000' ]

let parse text =
  let rec split words current quote at =
    if at = String.length text then
      match quote with
      | Some _ -> Error (`Command_line Unterminated_quote)
      | None -> Ok (List.rev (Option.fold ~none:words ~some:(fun word -> Buffer.contents word :: words) current))
    else
      let c = text.[at] in
      match (quote, c) with
      | _, c when List.mem c metacharacters -> Error (`Command_line (Metacharacter c))
      | Some open_, c when c = open_ -> split words current None (at + 1)
      | Some _, c ->
          let word = Option.value ~default:(Buffer.create 8) current in
          Buffer.add_char word c;
          split words (Some word) quote (at + 1)
      | None, (' ' | '\t') -> split (Option.fold ~none:words ~some:(fun word -> Buffer.contents word :: words) current) None None (at + 1)
      | None, (('\'' | '"') as open_) -> split words (Some (Option.value ~default:(Buffer.create 8) current)) (Some open_) (at + 1)
      | None, c ->
          let word = Option.value ~default:(Buffer.create 8) current in
          Buffer.add_char word c;
          split words (Some word) None (at + 1)
  in
  let leaves word =
    String.starts_with ~prefix:"/" word
    || List.mem ".." (String.split_on_char '/' word)
    || Option.fold ~none:false ~some:(fun at -> String.starts_with ~prefix:"/" (String.sub word (at + 1) (String.length word - at - 1))) (String.index_opt word '=')
  in
  Result.bind (split [] None None 0) (function
    | [] -> Error (`Command_line Empty)
    | words -> (
        match List.find_opt leaves words with
        | Some word -> Error (`Command_line (Leaves_folder word))
        | None -> Ok { words; text = String.trim text }))

let words t = t.words

let allowed_by allowed command =
  let rec begins prefix words = match (prefix, words) with [], _ -> true | p :: prefix, w :: words -> p = w && begins prefix words | _ :: _, [] -> false in
  List.find_opt (fun entry -> begins entry.words command.words) allowed

let to_string t = t.text
