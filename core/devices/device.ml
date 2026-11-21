type t = { id : Protocol.device_id; name : Collab.Person.Name.t }

let make ~id ~name = { id; name }
