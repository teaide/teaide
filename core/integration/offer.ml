type 'call t =
  | Offer : { name : string; about : string; access : Client.access; arguments : 'a Derived.arguments; call : 'a -> 'call } -> 'call t

type error = Unoffered of string | Malformed of string

let served ~touches serve (Offer { name; about; access; arguments; call }) =
  Hub.typed ~name ~about ~touches:(fun asked -> touches (call asked)) access arguments (fun asked ~given -> serve (call asked) ~given)

let read offers ~tool given =
  Option.fold
    ~none:(Error (`Offer (Unoffered tool)))
    ~some:(fun (Offer { arguments; call; _ }) ->
      Result.map_error (fun (`Arguments why) -> `Offer (Malformed (tool ^ ": " ^ why))) (Result.map call (Derived.given arguments given)))
    (List.find_opt (fun (Offer { name; _ }) -> name = tool) offers)
