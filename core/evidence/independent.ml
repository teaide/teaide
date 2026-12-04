type t = { approver : Person.t; at : float; seq : int }

let of_ruling ~(asker : Person.t) ~operators (ruling : Ruling.t) =
  match ruling.verdict with
  | Asks_changes _ -> None
  | Approves ->
      Option.fold
        ~none:(Some { approver = ruling.by; at = ruling.at; seq = ruling.seq })
        ~some:(fun _ -> None)
        (List.find_opt (fun (insider : Person.t) -> String.equal insider.handle ruling.by.handle) (asker :: operators))

let to_json t = `Assoc [ ("approver", Person.to_json t.approver); ("at", `Float t.at); ("seq", `Int t.seq) ]
