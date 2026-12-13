type reader = Owner | Guest

let shown reader (event : Protocol.event) =
  match (reader, event.body) with
  | Guest, (Device_paired _ | Device_revoked _) -> None
  | (Owner | Guest), _ -> Some event
