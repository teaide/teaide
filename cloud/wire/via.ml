type t = With of Provider.t | At_work | Local

let to_string = function With provider -> Provider.to_string provider | At_work -> "sso" | Local -> "local"

let of_string text =
  Option.fold
    ~none:(List.find_opt (fun via -> String.equal (to_string via) text) [ At_work; Local ])
    ~some:(fun provider -> Some (With provider))
    (Provider.of_string text)

let label = function With provider -> Provider.label provider | At_work -> "SSO" | Local -> "a local sign-in"
