open Jsonkit.Primitives

type t = { after : int; kinds : string list; conversation : string option; wait : float }
type refusal = Misshaped of { field : string; expected : string }

(** An event kind of the protocol. *)
module Kind = Derived.One_of (struct
  type t = string

  let all = List.map (fun (event : Schema.message) -> event.kind) Schema.protocol.events
  let to_string kind = kind
end)

(** What the tool takes. *)
type arguments = {
  after : (int[@minimum 0]) option; [@option] [@description "The cursor: events after this sequence number. 0 reads from the start."]
  kinds : Kind.t list option; [@option] [@description "Only events of these kinds, such as room.said or chat.appeared; all when absent."]
  conversation : string option; [@option] [@description "Only events of this conversation (a room's or a chat's id)."]
  wait : (float[@minimum 0.] [@maximum 60.]) option; [@option] [@description "Seconds to wait for a first event; 0 answers at once."]
}
[@@deriving of_json, jsonschema] [@@disallow_extra_fields]

(** An event as the page gets it, for what a listen keeps. *)
type heard = { seq : int; kind : string; payload : Derived.Foreign.t } [@@deriving of_json]

(** What a listen answers. *)
type answered = { events : Derived.Foreign.t list; cursor : int } [@@deriving to_json]

let name = "listen"
let most = 200

let listed =
  {
    Mcp_wire.Tool.name;
    description =
      Some
        "Read the events your page follows (the room, chats, people, agents, asks), after a cursor; filter by kind and \
         conversation; waits up to `wait` seconds for the first. Answers {events, cursor}: pass cursor as `after` next.";
    input_schema = Some (Foreign (Yojson.Safe.to_basic (Derived.declared arguments_jsonschema)));
    output_schema = None;
    annotations = Some { read_only_hint = Some true };
  }

let of_arguments json =
  Result.bind
    (Result.map_error (fun (`Arguments expected) -> Misshaped { field = "arguments"; expected }) (Derived.given { schema = arguments_jsonschema; of_json = arguments_of_json } json))
    (fun (given : arguments) ->
      match given.after with
      | Some after when after < 0 -> Error (Misshaped { field = "after"; expected = "a sequence number, 0 or more" })
      | after ->
          Ok
            ({
               after = Option.value ~default:0 after;
               kinds = List.map (fun (Kind.One kind) -> kind) (Option.value ~default:[] given.kinds);
               conversation = given.conversation;
               wait = Float.min 60. (Float.max 0. (Option.value ~default:0. given.wait));
             }
              : t))

let explained (Misshaped { field; expected }) = "listen: " ^ field ^ " should be " ^ expected ^ "."
let answer ~cursor events = (answered_to_json { events = List.map Derived.Foreign.taken events; cursor } :> Yojson.Safe.t)

let kept (listen : t) ~cursor events =
  let rec mentions conversation = function
    | `List items -> List.exists (mentions conversation) items
    | json ->
        Option.fold ~none:false
          ~some:(List.exists (fun (key, value) -> (key = "conversation" && value = `String conversation) || mentions conversation value))
          (Derived.Object.fields json)
  in
  let kept =
    List.filter_map
      (fun event ->
        Option.bind (Result.to_option (Derived.read heard_of_json event)) (fun heard ->
            match
              (listen.kinds = [] || List.mem heard.kind listen.kinds)
              && Option.fold ~none:true ~some:(fun conversation -> mentions conversation (Derived.Foreign.to_json heard.payload)) listen.conversation
            with
            | true -> Some (heard.seq, event)
            | false -> None))
      events
  in
  match List.filteri (fun at _ -> at < most) kept with
  | [] -> None
  | taken ->
      let cursor = match List.length kept > most with true -> fst (List.nth taken (most - 1)) | false -> cursor in
      Some (answer ~cursor (List.map snd taken))
