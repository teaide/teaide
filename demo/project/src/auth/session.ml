let validate token =
  match Store.find token with
  | Some session -> Ok session
  | None -> Error `Unknown
