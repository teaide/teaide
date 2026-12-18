type t = string

let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

let fresh random =
  let octets = random 5 in
  let bits = String.fold_left (fun bits c -> (bits lsl 8) lor Char.code c) 0 octets in
  String.init 8 (fun index -> alphabet.[(bits lsr (35 - (5 * index))) land 31])

let of_string text =
  let symbol c =
    match Char.uppercase_ascii c with
    | 'I' | 'L' -> Some '1'
    | 'O' -> Some '0'
    | upper -> Option.map (fun _ -> upper) (String.index_opt alphabet upper)
  in
  let kept = String.concat "" (String.split_on_char '-' (String.trim text)) in
  match String.length kept with
  | 8 ->
      String.fold_right (fun c read -> Option.bind read (fun rest -> Option.map (fun one -> String.make 1 one ^ rest) (symbol c))) kept (Some "")
  | _ -> None

let to_string t = String.sub t 0 4 ^ "-" ^ String.sub t 4 4
let equal left right = String.equal left right
