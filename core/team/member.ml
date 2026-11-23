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

let stands_for t owners =
  let names =
    ("@" ^ Handle.to_string t.profile.handle)
    :: (Option.to_list (Option.map (fun login -> "@" ^ String.lowercase_ascii login) t.profile.github)
       @ List.filter (fun email -> email <> "") [ String.lowercase_ascii t.profile.email ])
  in
  List.filter
    (fun owner ->
      let owner = String.lowercase_ascii owner in
      List.mem owner names
      ||
      match String.index_opt owner '/' with
      | Some slash -> t.profile.team <> "" && String.sub owner (slash + 1) (String.length owner - slash - 1) = String.lowercase_ascii t.profile.team
      | None -> false)
    owners
