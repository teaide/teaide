type t = Github | Google | Microsoft | Apple

let all = [ Github; Google; Apple; Microsoft ]
let to_string = function Github -> "github" | Google -> "google" | Microsoft -> "microsoft" | Apple -> "apple"
let of_string text = List.find_opt (fun provider -> String.equal (to_string provider) text) all
let label = function Github -> "GitHub" | Google -> "Google" | Microsoft -> "Microsoft" | Apple -> "Apple"
