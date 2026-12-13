type program = Digest.t

let program sources = Digest.string (String.concat "\000" sources)

let copy program ~shipped =
  Option.fold ~none:Consent.Foreign ~some:(fun _ -> Consent.Shipped) (Option.bind program (fun digest -> List.find_opt (Digest.equal digest) shipped))

type answer = Unasked | Unanswered | Allowed | Denied

let standing provenance ~installed ~rights answer =
  match (provenance, installed, answer) with
  | Some Consent.Shipped, _, _ -> Manifest.Granted
  | _, Some agreed, _ when agreed = rights -> Granted
  | _, _, Allowed -> Granted
  | (Some (Consent.Made | Foreign | Serving _) | None), _, (Unasked | Unanswered | Denied) -> Withheld
