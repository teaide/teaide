open Lwt.Syntax
open Jsonkit.Primitives

type age = Current | Older
type t = { model : string; name : string; age : age }

module Claude_code = struct
  type asking = Control_request [@name "control_request"] [@@deriving to_json] [@@compact_variants]
  type subtype = Initialize [@name "initialize"] [@@deriving to_json] [@@compact_variants]
  type body = { subtype : subtype } [@@deriving to_json]
  type request = { type_ : asking; [@key "type"] request_id : string; request : body } [@@deriving to_json]

  type row = {
    value : string;
    resolved : string option; [@key "resolvedModel"] [@option]
    display : string option; [@key "displayName"] [@option]
    overflow : bool option; [@option]
  }
  [@@deriving of_json]

  type answer = { models : row list option [@option] } [@@deriving of_json]
  type response = { response : answer option [@option] } [@@deriving of_json]
  type line = { response : response option [@option] } [@@deriving of_json]
end

let distinct listed =
  List.fold_left
    (fun kept one ->
      match List.exists (fun other -> String.equal other.model one.model) kept with
      | true -> List.map (fun other -> if String.equal other.model one.model then { other with name = one.name } else other) kept
      | false -> kept @ [ one ])
    [] listed

let claude wire =
  let rec answered () =
    let* line = Wire.receive wire in
    match line with
    | None -> Lwt.map (fun ended -> Error (Problem.Ended ended)) (Wire.ended wire)
    | Some json -> (
        match Derived.Foreign.read Claude_code.line_of_json json with
        | Ok { response = Some { response = Some { models = Some rows } } } -> 
            Lwt.return_ok
              (distinct
                 (List.map
                    (fun ({ value; resolved; display; overflow } : Claude_code.row) ->
                      let model = Option.value ~default:value resolved in
                      { model; name = Option.value ~default:model display; age = (match overflow with Some true -> Older | Some false | None -> Current) })
                    rows))
        | Ok _ | Error _ -> answered ())
  in
  Lwt.finalize
    (fun () ->
      let* () =
        Wire.send wire (Claude_code.request_to_json { type_ = Control_request; request_id = "models"; request = { subtype = Initialize } })
      in
      answered ())
    (fun () -> Wire.close wire)
