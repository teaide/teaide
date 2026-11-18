let member key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let items json = match json with `List items -> items | _ -> []
let text json = match json with `String text -> text | _ -> ""
let number json = match json with `Int number -> Some number | _ -> None
let present json = match json with `Null -> None | given -> Some given
