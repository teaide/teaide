module Subject = struct
  type t = string

  let of_string text =
    match String.length text with
    | length when length >= 1 && length <= 1024 && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) text -> Some text
    | _ -> None

  let to_string t = t
end

type t =
  | Github of { user : int }
  | Google of Subject.t
  | Microsoft of { tenant : Subject.t; user : Subject.t }
  | Apple of Subject.t
  | Work of { issuer : Subject.t; user : Subject.t }
  | Dev of Name.t

let via = function
  | Github _ -> Via.With Github
  | Google _ -> With Google
  | Microsoft _ -> With Microsoft
  | Apple _ -> With Apple
  | Work _ -> At_work
  | Dev _ -> Local

let provider = function Dev _ -> "dev" | identity -> Via.to_string (via identity)

let subject = function
  | Github { user } -> string_of_int user
  | Google user | Apple user -> user
  | Microsoft { tenant; user } | Work { issuer = tenant; user } -> tenant ^ " " ^ user
  | Dev name -> Name.to_string name

let of_parts ~provider ~subject =
  let pair make = Option.bind (String.index_opt subject ' ') (fun at ->
      Option.bind (Subject.of_string (String.sub subject 0 at)) (fun first ->
          Option.map (make first) (Subject.of_string (String.sub subject (at + 1) (String.length subject - at - 1)))))
  in
  Option.bind (match provider with "dev" -> Some Via.Local | "local" -> None | word -> Via.of_string word) (function
    | Via.With Github -> Option.bind (int_of_string_opt subject) (fun user -> match user > 0 && string_of_int user = subject with true -> Some (Github { user }) | false -> None)
    | With Google -> Option.map (fun user -> Google user) (Subject.of_string subject)
    | With Apple -> Option.map (fun user -> Apple user) (Subject.of_string subject)
    | With Microsoft -> pair (fun tenant user -> Microsoft { tenant; user })
    | At_work -> pair (fun issuer user -> Work { issuer; user })
    | Local -> Option.map (fun name -> Dev name) (Name.of_string subject))
