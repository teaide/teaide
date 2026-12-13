type up =
  | Offer of { device : string; author : string; email : string; offers : Protocol.agent_offer list }
  | Brought of { runtime : Protocol.brought_runtime; model : string; terms : Protocol.brought_terms }
  | Not_brought of { why : string }
  | Call of { call : int; tool : string; arguments : Yojson.Safe.t }
  | Replied of { turn : int; text : string }
  | Turn_failed of { turn : int; why : string }
  | Spent of { tokens : int; cost : float option }
  | Paused of Protocol.brought_state
  | Taken_back

type down =
  | Welcome of { owner : string; room : string }
  | Bring_asked of { runtime : Protocol.brought_runtime; terms : Protocol.brought_terms }
  | Granted of { agent : string; lane : string; tools : Yojson.Safe.t list }
  | Turn of { turn : int; text : string }
  | Answered of { call : int; result : Yojson.Safe.t }
  | Failed of { call : int; error : Yojson.Safe.t }
  | Pause_asked of Protocol.brought_state
  | Take_back_asked
  | Stopped of { why : string }

let tagged kind fields = `Assoc (("kind", `String kind) :: fields)

let up_to_json = function
  | Offer { device; author; email; offers } ->
      tagged "offer"
        [ ("device", `String device); ("author", `String author); ("email", `String email); ("offers", `List (List.map Protocol.agent_offer_to_json offers)) ]
  | Brought { runtime; model; terms } ->
      tagged "brought" [ ("runtime", Protocol.brought_runtime_to_json runtime); ("model", `String model); ("terms", Protocol.brought_terms_to_json terms) ]
  | Not_brought { why } -> tagged "not_brought" [ ("why", `String why) ]
  | Call { call; tool; arguments } -> tagged "call" [ ("call", `Int call); ("tool", `String tool); ("arguments", arguments) ]
  | Replied { turn; text } -> tagged "replied" [ ("turn", `Int turn); ("text", `String text) ]
  | Turn_failed { turn; why } -> tagged "turn_failed" [ ("turn", `Int turn); ("why", `String why) ]
  | Spent { tokens; cost } -> tagged "spent" [ ("tokens", `Int tokens); ("cost", Option.fold ~none:`Null ~some:(fun cost -> `Float cost) cost) ]
  | Paused state -> tagged "paused" [ ("state", Protocol.brought_state_to_json state) ]
  | Taken_back -> tagged "taken_back" []

let down_to_json = function
  | Welcome { owner; room } -> tagged "welcome" [ ("owner", `String owner); ("room", `String room) ]
  | Bring_asked { runtime; terms } -> tagged "bring_asked" [ ("runtime", Protocol.brought_runtime_to_json runtime); ("terms", Protocol.brought_terms_to_json terms) ]
  | Granted { agent; lane; tools } -> tagged "granted" [ ("agent", `String agent); ("lane", `String lane); ("tools", `List tools) ]
  | Turn { turn; text } -> tagged "turn" [ ("turn", `Int turn); ("text", `String text) ]
  | Answered { call; result } -> tagged "answered" [ ("call", `Int call); ("result", result) ]
  | Failed { call; error } -> tagged "failed" [ ("call", `Int call); ("error", error) ]
  | Pause_asked state -> tagged "pause_asked" [ ("state", Protocol.brought_state_to_json state) ]
  | Take_back_asked -> tagged "take_back_asked" []
  | Stopped { why } -> tagged "stopped" [ ("why", `String why) ]

let fields json = match json with `Assoc fields -> fields | _ -> []
let text json key = match List.assoc_opt key (fields json) with Some (`String text) -> Some text | _ -> None
let number json key = match List.assoc_opt key (fields json) with Some (`Int n) -> Some n | _ -> None
let member json key = Option.value ~default:`Null (List.assoc_opt key (fields json))
let parsed decode json key = Result.to_option (decode (member json key))
let ( let* ) = Option.bind

let up_of_json json =
  let* kind = text json "kind" in
  match kind with
  | "offer" ->
      let* device = text json "device" in
      let* author = text json "author" in
      let* email = text json "email" in
      let* offers = match member json "offers" with `List offers -> Some (List.filter_map (fun offer -> Result.to_option (Protocol.agent_offer_of_json offer)) offers) | _ -> None in
      Some (Offer { device; author; email; offers })
  | "brought" ->
      let* runtime = parsed Protocol.brought_runtime_of_json json "runtime" in
      let* model = text json "model" in
      let* terms = parsed Protocol.brought_terms_of_json json "terms" in
      Some (Brought { runtime; model; terms })
  | "not_brought" -> Option.map (fun why -> Not_brought { why }) (text json "why")
  | "call" ->
      let* call = number json "call" in
      let* tool = text json "tool" in
      Some (Call { call; tool; arguments = member json "arguments" })
  | "replied" ->
      let* turn = number json "turn" in
      let* text = text json "text" in
      Some (Replied { turn; text })
  | "turn_failed" ->
      let* turn = number json "turn" in
      let* why = text json "why" in
      Some (Turn_failed { turn; why })
  | "spent" ->
      let* tokens = number json "tokens" in
      Some (Spent { tokens; cost = (match member json "cost" with `Float cost -> Some cost | `Int cost -> Some (float_of_int cost) | _ -> None) })
  | "paused" -> Option.map (fun state -> Paused state) (parsed Protocol.brought_state_of_json json "state")
  | "taken_back" -> Some Taken_back
  | _ -> None

let down_of_json json =
  let* kind = text json "kind" in
  match kind with
  | "welcome" ->
      let* owner = text json "owner" in
      let* room = text json "room" in
      Some (Welcome { owner; room })
  | "bring_asked" ->
      let* runtime = parsed Protocol.brought_runtime_of_json json "runtime" in
      let* terms = parsed Protocol.brought_terms_of_json json "terms" in
      Some (Bring_asked { runtime; terms })
  | "granted" ->
      let* agent = text json "agent" in
      let* lane = text json "lane" in
      let* tools = match member json "tools" with `List tools -> Some tools | _ -> None in
      Some (Granted { agent; lane; tools })
  | "turn" ->
      let* turn = number json "turn" in
      let* text = text json "text" in
      Some (Turn { turn; text })
  | "answered" -> Option.map (fun call -> Answered { call; result = member json "result" }) (number json "call")
  | "failed" -> Option.map (fun call -> Failed { call; error = member json "error" }) (number json "call")
  | "pause_asked" -> Option.map (fun state -> Pause_asked state) (parsed Protocol.brought_state_of_json json "state")
  | "take_back_asked" -> Some Take_back_asked
  | "stopped" -> Option.map (fun why -> Stopped { why }) (text json "why")
  | _ -> None

module Secrets = struct
  type t = string list

  let of_list secrets = List.sort_uniq String.compare (List.filter (fun secret -> String.length secret >= 8) secrets)
end

module Outbound = struct
  type t = string
  type refusal = Carries_credential

  let of_up secrets up =
    let json = up_to_json up in
    let encoded = Yojson.Safe.to_string json in
    let contains haystack needle =
      let n = String.length needle and h = String.length haystack in
      let rec at i = i + n <= h && (String.sub haystack i n = needle || at (i + 1)) in
      at 0
    in
    let rec leaves = function
      | `String text -> [ text ]
      | `Assoc fields -> List.concat_map (fun (key, value) -> key :: leaves value) fields
      | `List items | `Tuple items -> List.concat_map leaves items
      | `Variant (tag, value) -> tag :: Option.fold ~none:[] ~some:leaves value
      | `Null | `Bool _ | `Int _ | `Intlit _ | `Float _ -> []
    in
    let texts = encoded :: leaves json in
    if List.exists (fun secret -> List.exists (fun text -> contains text secret) texts) secrets then Error (`Wire Carries_credential) else Ok encoded
end
