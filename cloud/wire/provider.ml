type t = Github [@name "github"] | Google [@name "google"] | Microsoft [@name "microsoft"] | Apple [@name "apple"] [@@deriving json] [@@compact_variants]

let all = [ Github; Google; Apple; Microsoft ]
let to_string provider = Derived.Word.said to_json provider
let of_string text = Derived.Word.read of_json text
let label = function Github -> "GitHub" | Google -> "Google" | Microsoft -> "Microsoft" | Apple -> "Apple"
