let command member held reader command =
  Result.bind
    (Result.map_error
       (fun (`Permit (Permit.Lacks { role; right; _ })) -> Protocol.Not_permitted { right = Right.to_string right; role = Role.to_protocol role })
       (Permit.grant member (Right.needed command)))
    (fun permit ->
      Result.bind
        (Option.fold held ~none:(Ok command) ~some:(fun held -> Asks.command held command))
        (fun command -> Result.map (fun command -> (permit, command)) (Veil.command reader command)))
