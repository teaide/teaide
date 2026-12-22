let theirs (reader : Veil.reader) ~owners (command : Protocol.command) =
  let settles owned = Option.fold ~none:(Ok command) ~some:(fun _ -> Error Protocol.Owner_only) (owners owned) in
  match (reader, command) with
  | Guest, (Consent_answer { consent; _ } | Consent_revoke { consent }) -> settles (Sight.Rights_ask consent)
  | Guest, (Chat_access_remove { app } | Bar_place { app; _ }) -> settles (Sight.Widget_app app)
  | (Owner | Guest), _ -> Ok command

let command member held reader ~owners command =
  Result.bind
    (Result.map_error
       (fun (`Permit (Permit.Lacks { role; right; _ })) -> Protocol.Not_permitted { right = Right.to_string right; role = Role.to_protocol role })
       (Permit.grant member (Right.needed command)))
    (fun permit ->
      Result.bind
        (Result.bind (theirs reader ~owners command) (fun command -> Option.fold held ~none:(Ok command) ~some:(fun held -> Asks.command held command)))
        (fun command -> Result.map (fun command -> (permit, command)) (Veil.command reader command)))
