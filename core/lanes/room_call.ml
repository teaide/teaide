open Jsonkit.Primitives

type role =
  | Builder [@name "builder"]
  | Answerer [@name "answerer"]
  | Reviewer [@name "reviewer"]
  | Tester [@name "tester"]
[@@deriving json, jsonschema] [@@compact_variants]

let role : Protocol.room_role -> role = function Room_builder -> Builder | Room_answerer -> Answerer | Room_reviewer -> Reviewer | Room_tester -> Tester
let as_room : role -> Protocol.room_role = function Builder -> Room_builder | Answerer -> Room_answerer | Reviewer -> Room_reviewer | Tester -> Room_tester

type saying = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  receiver : string; [@key "to"] [@description "The agent's name."]
  text : string; [@description "What to say."]
}
[@@deriving json, jsonschema]

type reading = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  from : int option; [@option] [@description "The first message's number, from 1."]
  count : int option; [@option] [@description "How many, at most 50."]
}
[@@deriving json, jsonschema]

type planning = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  title : string; [@description "The task in a few words."]
}
[@@deriving json, jsonschema]

type retitling = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  task : int; [@description "The task's number."]
  title : string; [@description "Its new title."]
}
[@@deriving json, jsonschema]

type claiming = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  task : int; [@description "The task's number."]
  holds : string list option; [@option] [@description "The files or top-level definitions it holds."]
  lease : int option; [@option] [@description "The lease you saw."]
}
[@@deriving json, jsonschema]

type giving = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  task : int; [@description "The task's number."]
  agent : string; [@description "The agent's name or key."]
  lease : int option; [@option] [@description "The lease seen, for a held task."]
}
[@@deriving json, jsonschema]

type casting = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  agent : string; [@description "The agent."]
  roles : role list; [@description "Its roles."]
}
[@@deriving json, jsonschema]

type narrowing = {
  thread : string option; [@option] [@description "The chat of the room; a room agent leaves it out, its own room is meant."]
  agent : string; [@description "The agent."]
  allowed : role list option; [@option] [@description "The roles it may have here."]
}
[@@deriving json, jsonschema]

type t =
  | Say of saying
  | Read of reading
  | Plan of planning
  | Retitle of retitling
  | Claim of claiming
  | Give of giving
  | Roles of casting
  | Narrow of narrowing

let thread = function
  | Say { thread; _ }
  | Read { thread; _ }
  | Plan { thread; _ }
  | Retitle { thread; _ }
  | Claim { thread; _ }
  | Give { thread; _ }
  | Roles { thread; _ }
  | Narrow { thread; _ } -> thread

let offers =
  [
    Integration.Offer.Offer
      {
        name = "say";
        about = "Speak to another agent of this room; it answers in a turn of its own.";
        access = Changes;
        arguments = { schema = saying_jsonschema; of_json = saying_of_json };
        call = (fun asked -> Say asked);
      };
    Offer
      {
        name = "read";
        about = "Read earlier messages of this chat, those your owner may see: numbered, the last 20 unless you say from where.";
        access = Reads;
        arguments = { schema = reading_jsonschema; of_json = reading_of_json };
        call = (fun asked -> Read asked);
      };
    Offer
      {
        name = "plan";
        about = "Write a task into the room's plan.";
        access = Changes;
        arguments = { schema = planning_jsonschema; of_json = planning_of_json };
        call = (fun asked -> Plan asked);
      };
    Offer
      {
        name = "retitle";
        about = "Retitle a task of the plan.";
        access = Changes;
        arguments = { schema = retitling_jsonschema; of_json = retitling_of_json };
        call = (fun asked -> Retitle asked);
      };
    Offer
      {
        name = "claim";
        about = "Take an open task, or set what you hold of yours, by the lease you hold it by.";
        access = Changes;
        arguments = { schema = claiming_jsonschema; of_json = claiming_of_json };
        call = (fun asked -> Claim asked);
      };
    Offer
      {
        name = "give";
        about = "Give a task to an agent: an open one, or a held one by the lease seen.";
        access = Changes;
        arguments = { schema = giving_jsonschema; of_json = giving_of_json };
        call = (fun asked -> Give asked);
      };
    Offer
      {
        name = "roles";
        about = "Set the roles of an agent you own: builder, answerer, reviewer, tester.";
        access = Changes;
        arguments = { schema = casting_jsonschema; of_json = casting_of_json };
        call = (fun asked -> Roles asked);
      };
    Offer
      {
        name = "narrow";
        about = "Narrow an agent's roles in your room to these, or leave it every role its owner gives.";
        access = Changes;
        arguments = { schema = narrowing_jsonschema; of_json = narrowing_of_json };
        call = (fun asked -> Narrow asked);
      };
  ]

type delivered = { delivered : string } [@@deriving to_json]
type tasked = { task : int; lease : int option [@option] [@drop_default] } [@@deriving to_json]
type cast = { roles : role list } [@@deriving to_json]
type narrowed = { agent : string } [@@deriving to_json]
type line = { number : int; line : string } [@@deriving to_json]
type lines = { total : int; messages : line list } [@@deriving to_json]
type answer = Delivered of delivered | Tasked of tasked | Cast of cast | Narrowed of narrowed | Lines of lines

let answer_to_json = function
  | Delivered answer -> delivered_to_json answer
  | Tasked answer -> tasked_to_json answer
  | Cast answer -> cast_to_json answer
  | Narrowed answer -> narrowed_to_json answer
  | Lines answer -> lines_to_json answer
