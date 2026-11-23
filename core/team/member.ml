type profile = {
  handle : Handle.t;
  name : string;
  email : string;
  team : string;
  title : string;
  layer : string option;
  github : string option;
}

type t = { profile : profile; seat : Seat.t; role : Role.t }
type error = Seat_too_low of { seat : Seat.t; role : Role.t }

let make profile ~seat ~role =
  if Role.rank role <= Role.rank (Seat.ceiling seat) then Ok { profile; seat; role } else Error (`Member (Seat_too_low { seat; role }))

let seated profile role = { profile; seat = Seat.for_role role; role }

let owns_as t owner =
  let owner = String.lowercase_ascii owner in
  owner = "@" ^ Handle.to_string t.profile.handle
  || Option.fold ~none:false ~some:(fun login -> owner = "@" ^ String.lowercase_ascii login) t.profile.github
  || (t.profile.email <> "" && owner = String.lowercase_ascii t.profile.email)
  ||
  match String.index_opt owner '/' with
  | Some slash when t.profile.team <> "" -> String.sub owner (slash + 1) (String.length owner - slash - 1) = String.lowercase_ascii t.profile.team
  | Some _ | None -> false
