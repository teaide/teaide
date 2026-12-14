open Jsonkit.Primitives

type kind = Issue [@name "issue"] | Board [@name "board"] [@@deriving json] [@@compact_variants]
type category = To_do [@name "to_do"] | In_progress [@name "in_progress"] | Done [@name "done"] [@@deriving json] [@@compact_variants]
type status = { name : string; category : category } [@@deriving json]
type source = Jira [@name "jira"] | Notion [@name "notion"] [@@deriving json] [@@compact_variants]
type origin = { source : source; key : string; url : string } [@@deriving json]

type relation =
  | Blocks [@name "blocks"]
  | Relates [@name "relates"]
  | Duplicates [@name "duplicates"]
  | Clones [@name "clones"]
  | Child_of [@name "child_of"]
  | Named of string [@name "named"]
[@@deriving json] [@@compact_variants]

type direction = Outward [@name "outward"] | Inward [@name "inward"] [@@deriving json] [@@compact_variants]
type target = Native of Chat.Ulid.t [@name "native"] | Foreign of origin [@name "foreign"] [@@deriving json] [@@compact_variants]

type field =
  | Title of string [@name "title"]
  | Body of string [@name "body"]
  | Status of status [@name "status"]
  | Assignee of string option [@name "assignee"]
  | Labels of string list [@name "labels"]
  | Columns of string list [@name "columns"]
  | Card of { issue : Chat.Ulid.t; column : string option [@option] } [@name "card"]
[@@deriving json] [@@compact_variants]

type change =
  | Created of kind [@name "created"]
  | Set of field [@name "set"]
  | Linked of { relation : relation; direction : direction; target : target } [@name "linked"]
  | Commented of string [@name "commented"]
  | Imported of origin [@name "imported"]
[@@deriving json] [@@compact_variants]

type t = { id : Chat.Ulid.t; subject : Chat.Ulid.t; stamp : Chat.Stamp.t; author : Chat.Author.t; change : change }

(** An event as a line of its sheet holds it. *)
type line = { id : Chat.Ulid.t; subject : Chat.Ulid.t; time : int; count : int; author : Chat.Author.t; change : change } [@@deriving json]

type refusal = Misread of Derived.fault

let category_of_string = function "done" -> Done | "in_progress" | "indeterminate" -> In_progress | _ -> To_do
let category_to_string = function To_do -> "to_do" | In_progress -> "in_progress" | Done -> "done"
let source_to_string = function Jira -> "jira" | Notion -> "notion"
let compare one other = match Chat.Stamp.compare one.stamp other.stamp with 0 -> Chat.Ulid.compare one.id other.id | order -> order

let to_json ({ id; subject; stamp; author; change } : t) =
  (line_to_json { id; subject; time = stamp.time; count = stamp.count; author; change } :> Yojson.Safe.t)

let of_json json =
  Result.bind
    (Result.map_error (fun (`Derived fault) -> `Event (Misread fault)) (Derived.read line_of_json json))
    (fun { id; subject; time; count; author; change } ->
      Option.fold
        ~none:(Error (`Event (Misread Misshapen)))
        ~some:(fun stamp -> Ok { id; subject; stamp; author; change })
        (Chat.Stamp.make ~time ~count))
