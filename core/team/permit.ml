type t = { member : Member.t; right : Right.t }
type refusal = Lacks of { handle : Handle.t; role : Role.t; right : Right.t }

let grant (member : Member.t) right =
  if List.mem right (Right.held member.role) then Ok { member; right }
  else Error (`Permit (Lacks { handle = member.profile.handle; role = member.role; right }))
