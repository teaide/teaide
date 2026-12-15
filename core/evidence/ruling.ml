open Jsonkit.Primitives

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

type word = Approve [@name "approve"] | Ask_changes [@name "ask-changes"] [@@deriving to_json] [@@compact_variants]
type wire = {
  by : Derived.Foreign.t;
  role : string;
  at : float;
  seq : int;
  verdict : word;
  note : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let to_json (t : t) =
  let role = match t.role with Role_guest -> "guest" | Role_member -> "member" | Role_builder -> "builder" | Role_approver -> "approver" in
  let verdict, note = match t.verdict with Approves -> (Approve, None) | Asks_changes note -> (Ask_changes, Some note) in
  (wire_to_json { by = Derived.Foreign.taken (Person.to_json t.by); role; at = t.at; seq = t.seq; verdict; note } :> Yojson.Safe.t)
