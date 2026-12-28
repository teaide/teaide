type t = float

let of_seconds seconds = seconds

let days_of_civil year month day =
  let year = if month <= 2 then year - 1 else year in
  let era = (if year >= 0 then year else year - 399) / 400 in
  let of_era = year - (era * 400) in
  let of_year = ((153 * (if month > 2 then month - 3 else month + 9)) + 2) / 5 + day - 1 in
  let of_century = (of_era * 365) + (of_era / 4) - (of_era / 100) + of_year in
  (era * 146097) + of_century - 719468

let of_rfc3339 text =
  let digits from count =
    match String.length text >= from + count && String.for_all (function '0' .. '9' -> true | _ -> false) (String.sub text from count) with
    | true -> int_of_string_opt (String.sub text from count)
    | false -> None
  in
  let at index char = String.length text > index && text.[index] = char in
  let fraction_ends =
    let rec past index = if index < String.length text && String.contains "0123456789" text.[index] then past (index + 1) else index in
    if at 19 '.' then past 20 else 19
  in
  let ahead_of_utc zone =
    match zone with
    | "Z" | "z" -> Some 0
    | _ ->
        Option.join
          (Scanf.sscanf_opt zone "%1[+-]%2[0-9]:%2[0-9]%!" (fun sign hours minutes ->
               match (int_of_string_opt (sign ^ "1"), int_of_string_opt ("0u" ^ hours), int_of_string_opt ("0u" ^ minutes)) with
               | Some sign, Some hours, Some minutes when hours < 24 && minutes < 60 -> Some (sign * ((hours * 3600) + (minutes * 60)))
               | _ -> None))
  in
  match String.length text < 20 with
  | true -> None
  | false -> (
  match
    ( (digits 0 4, digits 5 2, digits 8 2),
      (digits 11 2, digits 14 2, digits 17 2),
      at 4 '-' && at 7 '-' && (at 10 'T' || at 10 't') && at 13 ':' && at 16 ':',
      ahead_of_utc (String.sub text fraction_ends (String.length text - fraction_ends)) )
  with
  | (Some year, Some month, Some day), (Some hour, Some minute, Some second), true, Some ahead
    when month >= 1 && month <= 12 && day >= 1 && day <= days_of_civil year (month + 1) 1 - days_of_civil year month 1 && hour < 24 && minute < 60 && second < 61 ->
      Some (float_of_int ((days_of_civil year month day * 86400) + (hour * 3600) + (minute * 60) + second - ahead))
  | _ -> None)

let to_rfc3339 seconds =
  let t = Unix.gmtime seconds in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec

let now () = Option.value ~default:(Unix.gettimeofday ()) (Option.bind (Sys.getenv_opt "TEAIDE_WAITING_NOW") of_rfc3339)

let age ~now at =
  let seconds = now -. at in
  match seconds with
  | seconds when seconds < 60. -> "now"
  | seconds when seconds < 3600. -> Printf.sprintf "%d min" (int_of_float (seconds /. 60.))
  | seconds when seconds < 86400. -> Printf.sprintf "%d h" (int_of_float (seconds /. 3600.))
  | seconds when seconds < 7. *. 86400. -> Printf.sprintf "%d d" (int_of_float (seconds /. 86400.))
  | _ ->
      let t = Unix.gmtime at in
      Printf.sprintf "%d %s" t.tm_mday (List.nth [ "Jan"; "Feb"; "Mar"; "Apr"; "May"; "Jun"; "Jul"; "Aug"; "Sep"; "Oct"; "Nov"; "Dec" ] t.tm_mon)
