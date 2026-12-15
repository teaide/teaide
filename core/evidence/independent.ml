open Jsonkit.Primitives

type t = { approver : Person.t; at : float; seq : int }

let of_ruling ~(asker : Person.t) ~operators (ruling : Ruling.t) =
  match ruling.verdict with
  | Asks_changes _ -> None
  | Approves ->
      Option.fold
        ~none:(Some { approver = ruling.by; at = ruling.at; seq = ruling.seq })
        ~some:(fun _ -> None)
        (List.find_opt (fun (insider : Person.t) -> String.equal insider.handle ruling.by.handle) (asker :: operators))

type wire = { approver : Derived.Foreign.t; at : float; seq : int } [@@deriving to_json]

let to_json (t : t) = (wire_to_json { approver = Derived.Foreign.taken (Person.to_json t.approver); at = t.at; seq = t.seq } :> Yojson.Safe.t)
