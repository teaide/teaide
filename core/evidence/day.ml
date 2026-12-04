type t = int

type view = { year : int; month : int; day : int }

let view t =
  let z = t + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let day = doy - (((153 * mp) + 2) / 5) + 1 in
  let month = if mp < 10 then mp + 3 else mp - 9 in
  { year = yoe + (era * 400) + (if month <= 2 then 1 else 0); month; day }

let make ~year ~month ~day =
  let shifted = if month <= 2 then year - 1 else year in
  let era = (if shifted >= 0 then shifted else shifted - 399) / 400 in
  let yoe = shifted - (era * 400) in
  let doy = (((153 * if month > 2 then month - 3 else month + 9) + 2) / 5) + day - 1 in
  let t = (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468 in
  match (view t = { year; month; day }, year >= 1970 && year <= 9999) with
  | true, true -> Some t
  | _ -> None

let of_string text =
  match String.split_on_char '-' text with
  | [ y; m; d ] when String.length y = 4 && String.length m = 2 && String.length d = 2 && String.for_all (function '0' .. '9' | '-' -> true | _ -> false) text ->
      Option.bind (int_of_string_opt y) (fun year ->
          Option.bind (int_of_string_opt m) (fun month -> Option.bind (int_of_string_opt d) (fun day -> make ~year ~month ~day)))
  | _ -> None

let to_string t =
  let { year; month; day } = view t in
  Printf.sprintf "%04d-%02d-%02d" year month day

let of_time time = int_of_float (Float.floor (time /. 86400.))
let start t = float_of_int t *. 86400.
let days ~from t = t - from
let add t days = t + days
