(** A piece of a Slack message's text, as the Web API writes it. *)
type piece =
  | Plain of string
  | User of { id : string; label : string option }  (** [<@U123>] or [<@U123|name>]. *)
  | Room of { id : string; label : string option }  (** [<#C123>] or [<#C123|general>]. *)
  | Everyone of string  (** [<!here>], [<!channel>], [<!everyone>]. *)
  | Group of { id : string; label : string option }  (** A user group, [<!subteam^S123|@team>]. *)
  | Link of { target : string; label : string option }  (** [<https://…|label>], [<mailto:…>]. *)
  | Marked of { body : string; label : string option }  (** Any other [<!…>], such as a date with its fallback. *)

let parse text =
  let n = String.length text in
  let labelled body = Option.fold ~none:(body, None) ~some:(fun bar -> (String.sub body 0 bar, Some (String.sub body (bar + 1) (String.length body - bar - 1)))) (String.index_opt body '|') in
  let read body =
    let head, label = labelled body in
    let after prefix = String.sub head (String.length prefix) (String.length head - String.length prefix) in
    match head with
    | _ when String.starts_with ~prefix:"@" head && String.length head > 1 -> User { id = after "@"; label }
    | _ when String.starts_with ~prefix:"#" head && String.length head > 1 -> Room { id = after "#"; label }
    | "!here" | "!channel" | "!everyone" -> Everyone (after "!")
    | _ when String.starts_with ~prefix:"!subteam^" head && String.length head > 9 -> Group { id = after "!subteam^"; label }
    | _ when String.starts_with ~prefix:"!" head -> Marked { body = after "!"; label }
    | _ when String.contains head ':' -> Link { target = head; label }
    | _ -> Plain ("<" ^ body ^ ">")
  in
  let rec go at pieces =
    match String.index_from_opt text at '<' with
    | None -> List.rev (if at < n then Plain (String.sub text at (n - at)) :: pieces else pieces)
    | Some opening -> (
        let pieces = if at < opening then Plain (String.sub text at (opening - at)) :: pieces else pieces in
        match (String.index_from_opt text (opening + 1) '>', String.index_from_opt text (opening + 1) '<') with
        | Some closing, next when closing > opening + 1 && Option.fold ~none:true ~some:(fun next -> closing < next) next ->
            go (closing + 1) (read (String.sub text (opening + 1) (closing - opening - 1)) :: pieces)
        | _ -> go (opening + 1) (Plain "<" :: pieces))
  in
  go 0 []

let rendered ~user ~room pieces =
  String.concat ""
    (List.map
       (function
         | Plain text -> text
         | User { id; label } -> "@" ^ Option.value ~default:(Option.value ~default:id label) (user id)
         | Room { id; label } -> "#" ^ Option.value ~default:(Option.value ~default:id label) (room id)
         | Everyone who -> "@" ^ who
         | Group { id; label } -> Option.fold ~none:("@" ^ id) ~some:(fun label -> if String.starts_with ~prefix:"@" label then label else "@" ^ label) label
         | Link { target; label } ->
             Option.value label
               ~default:(if String.starts_with ~prefix:"mailto:" target then String.sub target 7 (String.length target - 7) else target)
         | Marked { body; label } -> Option.value ~default:body label)
       pieces)
