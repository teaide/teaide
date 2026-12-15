open Jsonkit.Primitives
open Derived.Lenient

module Lines = struct
  type t = string

  let of_json = function `String text -> text | json -> String.concat "\n" (list_of_json string_of_json json)
  let to_json text = list_to_json string_to_json (String.split_on_char '\n' text)
end

type wait = Never | Seconds of float

let wait_of_json = function `String "never" -> Never | json -> Seconds (float_of_json json)
let wait_to_json = function Never -> `String "never" | Seconds seconds -> float_to_json seconds

type counted = Estimated [@name "estimated"] [@@deriving json] [@@compact_variants]
type estimate = { input : int; output : int } [@@deriving json]

type turn = {
  reply : Lines.t option; [@option] [@drop_default]
  thinking : Lines.t option; [@option] [@drop_default]
  input : int option; [@option] [@drop_default]
  output : int option; [@option] [@drop_default]
  cached : int option; [@option] [@drop_default]
  written : int option; [@option] [@drop_default]
  counted : counted option; [@option] [@drop_default]
  wait : wait option; [@option] [@drop_default]
  estimated : estimate option; [@option] [@drop_default]
  model : string option; [@option] [@drop_default]
}
[@@deriving json]

type part = {
  part : string option; [@option] [@drop_default]
  turns : turn list option; [@option] [@drop_default]
  again : turn list option; [@option] [@drop_default]
}
[@@deriving json]

type goal = {
  goal : string option; [@option] [@drop_default]
  planner : turn list option; [@option] [@drop_default]
  parts : part list option; [@option] [@drop_default]
}
[@@deriving json]

type question = { question : string option; [@option] [@drop_default] turns : turn list option [@option] [@drop_default] } [@@deriving json]
type made = { widget : string option; [@option] [@drop_default] turns : turn list option [@option] [@drop_default] } [@@deriving json]
type arranged = { words : string option; [@option] [@drop_default] turns : turn list option [@option] [@drop_default] } [@@deriving json]
type critiqued = { subject : string option; [@option] [@drop_default] turns : turn list option [@option] [@drop_default] } [@@deriving json]

type agent = { name : string option; [@option] [@drop_default] brand : string option; [@option] [@drop_default] model : string option [@option] [@drop_default] }
[@@deriving json]

type t = {
  agent : agent option; [@option] [@drop_default]
  goals : goal list option; [@option] [@drop_default]
  questions : question list option; [@option] [@drop_default]
  widgets : made list option; [@option] [@drop_default]
  arrangements : arranged list option; [@option] [@drop_default]
  resolutions : arranged list option; [@option] [@drop_default]
  critiques : critiqued list option; [@option] [@drop_default]
}
[@@deriving json]

let empty = { agent = None; goals = None; questions = None; widgets = None; arrangements = None; resolutions = None; critiques = None }
let own = [ "agent"; "goals"; "questions"; "widgets"; "arrangements"; "resolutions"; "critiques" ]
