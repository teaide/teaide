type t = { handle : string; name : string }

let of_steerer (steerer : Protocol.steerer) = { handle = steerer.person; name = steerer.name }
let to_json t = `Assoc [ ("handle", `String t.handle); ("name", `String t.name) ]
