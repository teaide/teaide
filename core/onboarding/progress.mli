(** A newcomer's way in, read from the project's journal: when they joined ([member.joined]), took the tour to its end
    (their own pick of the tour's last step), had a question answered, were granted an access they asked for, started
    a goal, accepted a change and saw it merged; and the time from joining to the first merge, the metric onboarding
    is measured by. The organization keeps each member's time in [<org>/onboarding/<person>.json], so the team's
    median comes from there; recording a time that is already there keeps it. *)

type step = Joined | Toured | Asked | Allowed | Started | Accepted | Merged

type t

(** The tour's arrangement key and its last step: picking it means the tour is done. *)
val tour : string * string

val steps : step list
val of_events : person:string -> Protocol.event list -> t
val at : t -> step -> float option
val first_merge : t -> (float * string) option
val step_to_string : step -> string
val to_json : t -> Yojson.Safe.t

type error = Unwritable of { path : string; report : string }

val record : folder:string -> name:string -> t -> (unit, [> `Progress of error ]) result
val team : folder:string -> (string * string * float) list
