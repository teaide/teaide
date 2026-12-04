type verdict = Approves | Asks_changes of string

type t = { by : Person.t; role : Protocol.team_role; verdict : verdict; at : float; seq : int }

let of_event (event : Protocol.event) =
  match event.body with
  | Review_ruled { item = Item_diff { diff = Diff_id change }; by; name; role; verdict; _ } ->
      Some
        ( change,
          {
            by = { handle = by; name };
            role;
            verdict = (match verdict with Verdict_approve -> Approves | Verdict_changes { note } -> Asks_changes note);
            at = event.ts;
            seq = event.seq;
          } )
  | _ -> None

let to_json t =
  `Assoc
    ([ ("by", Person.to_json t.by); ("role", `String (match t.role with Role_guest -> "guest" | Role_member -> "member" | Role_builder -> "builder" | Role_approver -> "approver")); ("at", `Float t.at); ("seq", `Int t.seq) ]
    @ match t.verdict with Approves -> [ ("verdict", `String "approve") ] | Asks_changes note -> [ ("verdict", `String "ask-changes"); ("note", `String note) ])
