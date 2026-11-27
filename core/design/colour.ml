type t = { red : float; green : float; blue : float; alpha : float }

let make ~red ~green ~blue ~alpha =
  let clamp low high value = if Float.is_nan value then low else Float.min high (Float.max low value) in
  { red = clamp 0. 255. red; green = clamp 0. 255. green; blue = clamp 0. 255. blue; alpha = clamp 0. 1. alpha }

let of_css text =
  let text = String.lowercase_ascii (String.trim text) in
  let numbers inside =
    List.filter_map
      (fun part ->
        match String.ends_with ~suffix:"%" part with
        | true -> Option.map (fun value -> `Percent value) (float_of_string_opt (String.sub part 0 (String.length part - 1)))
        | false -> Option.map (fun value -> `Plain value) (float_of_string_opt part))
      (List.filter (fun part -> part <> "")
         (String.split_on_char ' ' (String.map (function ',' | '/' | '(' | ')' -> ' ' | c -> c) inside)))
  in
  let channel = function `Percent value -> value *. 2.55 | `Plain value -> value in
  let alpha = function `Percent value -> value /. 100. | `Plain value -> value in
  let hex digits = Option.map float_of_int (int_of_string_opt ("0x" ^ digits)) in
  let within prefix = String.sub text (String.length prefix) (String.length text - String.length prefix) in
  match text with
  | "transparent" -> Some (make ~red:0. ~green:0. ~blue:0. ~alpha:0.)
  | _ when String.starts_with ~prefix:"rgb" text -> (
      match numbers (within (if String.starts_with ~prefix:"rgba" text then "rgba" else "rgb")) with
      | [ r; g; b ] -> Some (make ~red:(channel r) ~green:(channel g) ~blue:(channel b) ~alpha:1.)
      | [ r; g; b; a ] -> Some (make ~red:(channel r) ~green:(channel g) ~blue:(channel b) ~alpha:(alpha a))
      | _ -> None)
  | _ when String.starts_with ~prefix:"color(srgb" text -> (
      let unit = function `Percent value -> value *. 2.55 | `Plain value -> value *. 255. in
      match numbers (within "color(srgb") with
      | [ r; g; b ] -> Some (make ~red:(unit r) ~green:(unit g) ~blue:(unit b) ~alpha:1.)
      | [ r; g; b; a ] -> Some (make ~red:(unit r) ~green:(unit g) ~blue:(unit b) ~alpha:(alpha a))
      | _ -> None)
  | _ when String.starts_with ~prefix:"#" text -> (
      let digits = within "#" in
      let pair at = hex (String.sub digits at 2) and single at = Option.map (fun value -> value *. 17.) (hex (String.make 1 digits.[at])) in
      let built r g b a = Option.bind r (fun red -> Option.bind g (fun green -> Option.bind b (fun blue -> Option.map (fun alpha -> make ~red ~green ~blue ~alpha) a))) in
      match String.length digits with
      | 3 -> built (single 0) (single 1) (single 2) (Some 1.)
      | 4 -> built (single 0) (single 1) (single 2) (Option.map (fun value -> value /. 255.) (single 3))
      | 6 -> built (pair 0) (pair 2) (pair 4) (Some 1.)
      | 8 -> built (pair 0) (pair 2) (pair 4) (Option.map (fun value -> value /. 255.) (pair 6))
      | _ -> None)
  | _ -> None

let over top below =
  let alpha = top.alpha +. (below.alpha *. (1. -. top.alpha)) in
  match alpha with
  | 0. -> make ~red:0. ~green:0. ~blue:0. ~alpha:0.
  | _ ->
      let mix a b = ((a *. top.alpha) +. (b *. below.alpha *. (1. -. top.alpha))) /. alpha in
      make ~red:(mix top.red below.red) ~green:(mix top.green below.green) ~blue:(mix top.blue below.blue) ~alpha

let contrast one other =
  let luminance colour =
    let linear value =
      let value = value /. 255. in
      if value <= 0.04045 then value /. 12.92 else Float.pow ((value +. 0.055) /. 1.055) 2.4
    in
    (0.2126 *. linear colour.red) +. (0.7152 *. linear colour.green) +. (0.0722 *. linear colour.blue)
  in
  let a = luminance one +. 0.05 and b = luminance other +. 0.05 in
  Float.max a b /. Float.min a b

let to_hex t = Printf.sprintf "#%02x%02x%02x" (int_of_float (Float.round t.red)) (int_of_float (Float.round t.green)) (int_of_float (Float.round t.blue))
