open Jsonkit.Primitives

type about = Running of { command : string } [@name "running"] | Request of { from : string; text : string } [@name "request"]
[@@deriving json] [@@compact_variants]

type answer = Yes [@name "yes"] | No [@name "no"] | Always [@name "always"] [@@deriving json] [@@compact_variants]

type up =
  | Offer of { device : string; author : string; email : string; offers : Protocol.agent_offer list } [@name "offer"]
  | Brought of { runtime : Protocol.brought_runtime; model : string; terms : Protocol.brought_terms; shared : string list [@default []] } [@name "brought"]
  | Not_brought of { why : string } [@name "not_brought"]
  | Mcp of { call : int; message : Derived.Foreign.t } [@name "mcp"]
  | Replied of { turn : int; text : string } [@name "replied"]
  | Turn_failed of { turn : int; why : string } [@name "turn_failed"]
  | Spent of { tokens : int; cost : float option [@option] } [@name "spent"]
  | Paused of Protocol.brought_state [@name "paused"]
  | Taken_back [@name "taken_back"]
  | Owner_answered of { ask : int; answer : answer } [@name "owner_answered"]
[@@deriving json] [@@compact_variants]

type down =
  | Welcome of { owner : string; room : string } [@name "welcome"]
  | Bring_asked of { runtime : Protocol.brought_runtime; terms : Protocol.brought_terms } [@name "bring_asked"]
  | Granted of { agent : string; lane : string } [@name "granted"]
  | Turn of { turn : int; text : string } [@name "turn"]
  | Turn_over of { turn : int } [@name "turn_over"]
  | Mcp_answer of { call : int; answer : Derived.Foreign.t option [@option] } [@name "mcp_answer"]
  | Pause_asked of Protocol.brought_state [@name "pause_asked"]
  | Take_back_asked [@name "take_back_asked"]
  | Stopped of { why : string } [@name "stopped"]
  | Owner_asked of { ask : int; about : about } [@name "owner_asked"]
  | Ask_over of { ask : int } [@name "ask_over"]
[@@deriving json] [@@compact_variants]

module Secrets = struct
  type t = string list

  let of_list secrets = List.sort_uniq String.compare (List.filter (fun secret -> String.length secret >= 8) secrets)
end

module Outbound = struct
  type t = string
  type refusal = Carries_credential

  let of_up secrets up =
    let json = up_to_json up in
    let encoded = Yojson.Basic.to_string json in
    let contains haystack needle =
      let n = String.length needle and h = String.length haystack in
      let rec at i = i + n <= h && (String.sub haystack i n = needle || at (i + 1)) in
      at 0
    in
    let rec leaves : Yojson.Basic.t -> string list = function
      | `String text -> [ text ]
      | `List items -> List.concat_map leaves items
      | value -> Option.fold ~none:[] ~some:(List.concat_map (fun (key, child) -> key :: leaves child)) (Derived.Object.fields value)
    in
    let texts = encoded :: leaves json in
    if List.exists (fun secret -> List.exists (fun text -> contains text secret) texts) secrets then Error (`Wire Carries_credential) else Ok encoded
end
