type about = Running of { command : string } | Request of { from : string; text : string }
type answer = Yes | No | Always

type up =
  | Offer of { device : string; author : string; email : string; offers : Protocol.agent_offer list }
  | Brought of { runtime : Protocol.brought_runtime; model : string; terms : Protocol.brought_terms; shared : string list  (** Her skills named in the room, when her terms share them. *) }
  | Not_brought of { why : string }
  | Mcp of { call : int; message : Yojson.Safe.t }
  | Replied of { turn : int; text : string }
  | Turn_failed of { turn : int; why : string }
  | Spent of { tokens : int; cost : float option }
  | Paused of Protocol.brought_state
  | Taken_back
  | Owner_answered of { ask : int; answer : answer }

type down =
  | Welcome of { owner : string; room : string }
  | Bring_asked of { runtime : Protocol.brought_runtime; terms : Protocol.brought_terms }
  | Granted of { agent : string; lane : string }
  | Turn of { turn : int; text : string }
  | Mcp_answer of { call : int; answer : Yojson.Safe.t option }
  | Pause_asked of Protocol.brought_state
  | Take_back_asked
  | Stopped of { why : string }
  | Owner_asked of { ask : int; about : about }

let tagged kind fields = `Assoc (("kind", `String kind) :: fields)

let up_to_json = function
  | Offer { device; author; email; offers } ->
      tagged "offer"
        [ ("device", `String device); ("author", `String author); ("email", `String email); ("offers", `List (List.map Protocol.agent_offer_to_json offers)) ]
  | Brought { runtime; model; terms; shared } ->
      tagged "brought"
        [
          ("runtime", Protocol.brought_runtime_to_json runtime);
          ("model", `String model);
          ("terms", Protocol.brought_terms_to_json terms);
          ("shared", `List (List.map (fun name -> `String name) shared));
        ]
  | Not_brought { why } -> tagged "not_brought" [ ("why", `String why) ]
  | Mcp { call; message } -> tagged "mcp" [ ("call", `Int call); ("message", message) ]
  | Replied { turn; text } -> tagged "replied" [ ("turn", `Int turn); ("text", `String text) ]
  | Turn_failed { turn; why } -> tagged "turn_failed" [ ("turn", `Int turn); ("why", `String why) ]
  | Spent { tokens; cost } -> tagged "spent" [ ("tokens", `Int tokens); ("cost", Option.fold ~none:`Null ~some:(fun cost -> `Float cost) cost) ]
  | Paused state -> tagged "paused" [ ("state", Protocol.brought_state_to_json state) ]
  | Taken_back -> tagged "taken_back" []
  | Owner_answered { ask; answer } ->
      tagged "owner_answered" [ ("ask", `Int ask); ("answer", `String (match answer with Yes -> "yes" | No -> "no" | Always -> "always")) ]

let down_to_json = function
  | Welcome { owner; room } -> tagged "welcome" [ ("owner", `String owner); ("room", `String room) ]
  | Bring_asked { runtime; terms } -> tagged "bring_asked" [ ("runtime", Protocol.brought_runtime_to_json runtime); ("terms", Protocol.brought_terms_to_json terms) ]
  | Granted { agent; lane } -> tagged "granted" [ ("agent", `String agent); ("lane", `String lane) ]
  | Turn { turn; text } -> tagged "turn" [ ("turn", `Int turn); ("text", `String text) ]
  | Mcp_answer { call; answer } -> tagged "mcp_answer" [ ("call", `Int call); ("answer", Option.value ~default:`Null answer) ]
  | Pause_asked state -> tagged "pause_asked" [ ("state", Protocol.brought_state_to_json state) ]
  | Take_back_asked -> tagged "take_back_asked" []
  | Stopped { why } -> tagged "stopped" [ ("why", `String why) ]
  | Owner_asked { ask; about = Running { command } } -> tagged "owner_asked" [ ("ask", `Int ask); ("running", `String command) ]
  | Owner_asked { ask; about = Request { from; text } } -> tagged "owner_asked" [ ("ask", `Int ask); ("from", `String from); ("text", `String text) ]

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
      Some (Brought { runtime; model; terms; shared = (match member json "shared" with `List names -> List.filter_map (function `String name -> Some name | _ -> None) names | _ -> []) })
  | "not_brought" -> Option.map (fun why -> Not_brought { why }) (text json "why")
  | "mcp" -> Option.map (fun call -> Mcp { call; message = member json "message" }) (number json "call")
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
  | "owner_answered" ->
      let* ask = number json "ask" in
      let* answer = match text json "answer" with Some "yes" -> Some Yes | Some "no" -> Some No | Some "always" -> Some Always | _ -> None in
      Some (Owner_answered { ask; answer })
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
      Some (Granted { agent; lane })
  | "turn" ->
      let* turn = number json "turn" in
      let* text = text json "text" in
      Some (Turn { turn; text })
  | "mcp_answer" ->
      Option.map (fun call -> Mcp_answer { call; answer = (match member json "answer" with `Null -> None | answer -> Some answer) }) (number json "call")
  | "pause_asked" -> Option.map (fun state -> Pause_asked state) (parsed Protocol.brought_state_of_json json "state")
  | "take_back_asked" -> Some Take_back_asked
  | "stopped" -> Option.map (fun why -> Stopped { why }) (text json "why")
  | "owner_asked" -> (
      let* ask = number json "ask" in
      match (text json "running", text json "from", text json "text") with
      | Some command, _, _ -> Some (Owner_asked { ask; about = Running { command } })
      | None, Some from, Some text -> Some (Owner_asked { ask; about = Request { from; text } })
      | None, _, _ -> None)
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
