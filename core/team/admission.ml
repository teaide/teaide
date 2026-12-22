let theirs (reader : Veil.reader) ~owners (command : Protocol.command) =
  match (reader, command) with
  | Guest, (Consent_answer { consent; _ } | Consent_revoke { consent }) -> Option.fold ~none:(Ok command) ~some:(fun _ -> Error Protocol.Owner_only) (owners consent)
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
