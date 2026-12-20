open Jsonkit.Primitives

type path = { path : string [@description "The file, relative to the lane."] } [@@deriving json, jsonschema]

type written = {
  path : string; [@description "The file, relative to the lane."]
  content : string; [@description "Its whole text."]
}
[@@deriving json, jsonschema]

type edited = {
  path : string; [@description "The file, relative to the lane."]
  old : string; [@description "The text there now, exactly once."]
  fresh : string; [@key "new"] [@description "What replaces it."]
}
[@@deriving json, jsonschema]

type command = { command : string [@description "The shell command, run in the lane's folder."] } [@@deriving json, jsonschema]
type t = Read of path | Write of written | Edit of edited | Run of command

let offers =
  [
    Integration.Offer.Offer
      {
        name = "read";
        about = "Read a file of your lane.";
        access = Reads;
        arguments = { schema = path_jsonschema; of_json = path_of_json };
        call = (fun asked -> Read asked);
      };
    Offer
      {
        name = "write";
        about = "Write a file of your lane, its whole text.";
        access = Changes;
        arguments = { schema = written_jsonschema; of_json = written_of_json };
        call = (fun asked -> Write asked);
      };
    Offer
      {
        name = "edit";
        about = "Replace one exact piece of a file of your lane.";
        access = Changes;
        arguments = { schema = edited_jsonschema; of_json = edited_of_json };
        call = (fun asked -> Edit asked);
      };
    Offer
      {
        name = "run";
        about = "Run a command in your lane, such as its tests; the room's owner may be asked first.";
        access = Changes;
        arguments = { schema = command_jsonschema; of_json = command_of_json };
        call = (fun asked -> Run asked);
      };
  ]

let hosted =
  List.map
    (fun (Integration.Offer.Offer { name; _ } as offer) ->
      Integration.Offer.served ~touches:(Fun.const Integration.Touch.Nothing) (fun _ ~given:_ -> Integration.Refusal.answer "not_in_a_lane" ("lane." ^ name ^ " works only in a room agent's turn, inside its lane")) offer)
    offers
