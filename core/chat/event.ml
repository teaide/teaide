open Jsonkit.Primitives

type turn =
  | Said of { text : string; context : Protocol.context_item list }
  | Answered of { reply_to : Ulid.t; text : string; sources : Protocol.citation list; tokens : int }
  | Unanswered of { reply_to : Ulid.t; fault : Protocol.question_fault }
  | Moved of { into : string; kind : Protocol.project_kind; by : Protocol.chat_mover }
  | Acted of Protocol.chat_action

type place = { worktree : string; branch : string option }
type pin = Pinned | Unpinned
type shelf = Active | Archived
type visibility = Private | Shared

type bound = Answered_in of { place : Native_session.place; reply : Ulid.t } | Fork_of of Native_session.place

type change =
  | Turn of { turn : turn; quoted : Ulid.t option }
  | Forked of { source : Ulid.t; through : Ulid.t }
  | Titled of string
  | Pin of pin
  | Shelf of shelf
  | Visibility of visibility
  | Deleted
  | Hidden
  | Placed of { project : Ulid.t; place : place }
  | Linked of place
  | Bound of bound

type t = { id : Ulid.t; conversation : Ulid.t; stamp : Stamp.t; author : Author.t; change : change }
type reach = Published | Local

type refusal = Misread of Derived.fault | Bad_place of string | Bad_session

(** An event as a line of the journal holds it. *)
module Line = struct
  type kind = Answered [@name "answered"] | Fork [@name "fork"] [@@deriving json, jsonschema] [@@compact_variants]

  type change =
    | Said of { text : string; context : Protocol.context_item list; quoted : Ulid.t option [@option] [@drop_default] } [@name "said"]
    | Answered of { reply_to : Ulid.t; text : string; sources : Protocol.citation list; tokens : int; quoted : Ulid.t option [@option] [@drop_default] }
        [@name "answered"]
    | Unanswered of { reply_to : Ulid.t; fault : Protocol.question_fault; quoted : Ulid.t option [@option] [@drop_default] } [@name "unanswered"]
    | Moved of { into : string; kind : Protocol.project_kind; by : Protocol.chat_mover; quoted : Ulid.t option [@option] [@drop_default] } [@name "moved"]
    | Acted of { action : Protocol.chat_action; quoted : Ulid.t option [@option] [@drop_default] } [@name "acted"]
    | Forked of { source : Ulid.t; through : Ulid.t } [@name "forked"]
    | Titled of { title : string } [@name "titled"]
    | Pinned [@name "pinned"]
    | Unpinned [@name "unpinned"]
    | Archived [@name "archived"]
    | Restored [@name "restored"]
    | Shared [@name "shared"]
    | Unshared [@name "unshared"]
    | Deleted [@name "deleted"]
    | Hidden [@name "hidden"]
    | Placed of { project : Ulid.t; worktree : string; branch : string option [@option] } [@name "placed"]
    | Linked of { worktree : string; branch : string option [@option] } [@name "linked"]
    | Bound of {
        reply : Ulid.t option; [@option] [@drop_default]
        runtime : Native_session.runtime;
        session : Native_session.Id.t;
        mark : string;
        kind : kind;
      } [@name "bound"]
  [@@deriving json, jsonschema] [@@compact_variants]

  type t = { id : Ulid.t; conversation : Ulid.t; time : int; count : int; author : Author.t; change : change } [@@deriving json, jsonschema]
end

let place ~worktree ~branch =
  match (worktree, Filename.is_relative worktree) with
  | "", _ | _, false -> Error (`Event (Bad_place worktree))
  | _, true -> Ok { worktree; branch = Option.bind branch (fun name -> if String.trim name = "" then None else Some name) }

let compare one other = match Stamp.compare one.stamp other.stamp with 0 -> Ulid.compare one.id other.id | order -> order
let reach t =
  match t.change with
  | Pin _ | Shelf _ | Hidden | Bound _ -> Local
  | Turn _ | Forked _ | Titled _ | Visibility _ | Deleted | Placed _ | Linked _ -> Published

let to_json { id; conversation; stamp; author; change } =
  let written : change -> Line.change = function
    | Turn { turn = Said { text; context }; quoted } -> Said { text; context; quoted }
    | Turn { turn = Answered { reply_to; text; sources; tokens }; quoted } -> Answered { reply_to; text; sources; tokens; quoted }
    | Turn { turn = Unanswered { reply_to; fault }; quoted } -> Unanswered { reply_to; fault; quoted }
    | Turn { turn = Moved { into; kind; by }; quoted } -> Moved { into; kind; by; quoted }
    | Turn { turn = Acted action; quoted } -> Acted { action; quoted }
    | Forked { source; through } -> Forked { source; through }
    | Titled title -> Titled { title }
    | Pin Pinned -> Pinned
    | Pin Unpinned -> Unpinned
    | Shelf Archived -> Archived
    | Shelf Active -> Restored
    | Visibility Shared -> Shared
    | Visibility Private -> Unshared
    | Deleted -> Deleted
    | Hidden -> Hidden
    | Placed { project; place = { worktree; branch } } -> Placed { project; worktree; branch }
    | Linked { worktree; branch } -> Linked { worktree; branch }
    | Bound (Answered_in { place = { runtime; session; mark }; reply }) -> Bound { reply = Some reply; runtime; session; mark; kind = Answered }
    | Bound (Fork_of { runtime; session; mark }) -> Bound { reply = None; runtime; session; mark; kind = Fork }
  in
  (Line.to_json { id; conversation; time = stamp.time; count = stamp.count; author; change = written change } :> Yojson.Safe.t)

let of_json json =
  let ( let* ) = Result.bind in
  let turn quoted turn = Ok (Turn { turn; quoted }) in
  let* { Line.id; conversation; time; count; author; change } =
    Result.map_error (fun (`Derived fault) -> `Event (Misread fault)) (Derived.read Line.of_json json)
  in
  let* stamp = Option.to_result ~none:(`Event (Misread Misshapen)) (Stamp.make ~time ~count) in
  let* change =
    match change with
    | Said { text; context; quoted } -> turn quoted (Said { text; context })
    | Answered { reply_to; text; sources; tokens; quoted } -> turn quoted (Answered { reply_to; text; sources; tokens })
    | Unanswered { reply_to; fault; quoted } -> turn quoted (Unanswered { reply_to; fault })
    | Moved { into; kind; by; quoted } -> turn quoted (Moved { into; kind; by })
    | Acted { action; quoted } -> turn quoted (Acted action)
    | Forked { source; through } -> Ok (Forked { source; through })
    | Titled { title } -> Ok (Titled title)
    | Pinned -> Ok (Pin Pinned)
    | Unpinned -> Ok (Pin Unpinned)
    | Archived -> Ok (Shelf Archived)
    | Restored -> Ok (Shelf Active)
    | Shared -> Ok (Visibility Shared)
    | Unshared -> Ok (Visibility Private)
    | Deleted -> Ok Deleted
    | Hidden -> Ok Hidden
    | Placed { project; worktree; branch } -> Result.map (fun place -> Placed { project; place }) (place ~worktree ~branch)
    | Linked { worktree; branch } -> Result.map (fun place -> Linked place) (place ~worktree ~branch)
    | Bound { reply = Some reply; runtime; session; mark; kind = Answered } -> Ok (Bound (Answered_in { place = { runtime; session; mark }; reply }))
    | Bound { reply = None; kind = Answered; _ } -> Error (`Event Bad_session)
    | Bound { runtime; session; mark; kind = Fork; _ } -> Ok (Bound (Fork_of { runtime; session; mark }))
  in
  Ok { id; conversation; stamp; author; change }
