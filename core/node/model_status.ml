open Jsonkit.Primitives

type provider =
  | Anthropic of { model : string }
  | Endpoint of { base_url : string; model : string }
  | Command of { command : string }
  | Replay of { script : string }
type key = Not_needed | In_environment of string | Kept | Missing of string
type t = Unset | Unreadable of string | Set of { provider : provider; key : key }

let anthropic_key () =
  let variable = "ANTHROPIC_API_KEY" in
  Option.fold ~none:(Missing variable) ~some:(function "" -> Missing variable | _ -> In_environment variable) (Sys.getenv_opt variable)

(** Whether a key is at hand, as an answer tells it. *)
type keyed = { key : string; variable : string option [@option] [@drop_default] } [@@deriving to_json]

type environment = { anthropic : keyed } [@@deriving to_json]

(** The model as an answer tells it. *)
type told = {
  state : string;
  reason : string option; [@option] [@drop_default]
  provider : string option; [@option] [@drop_default]
  base_url : string option; [@option] [@drop_default]
  model : string option; [@option] [@drop_default]
  command : string option; [@option] [@drop_default]
  script : string option; [@option] [@drop_default]
  key : string option; [@option] [@drop_default]
  variable : string option; [@option] [@drop_default]
}
[@@deriving to_json]

let keyed = function
  | Not_needed -> { key = "not_needed"; variable = None }
  | In_environment variable -> { key = "present"; variable = Some variable }
  | Kept -> { key = "present"; variable = Some "TeaIDE Settings" }
  | Missing variable -> { key = "missing"; variable = Some variable }

let read ~project =
  let file = List.fold_left Filename.concat project [ ".teaide"; "model.json" ] in
  match Yojson.Safe.from_file file with
  | exception Sys_error _ -> Unset
  | exception Yojson.Json_error report -> Unreadable report
  | json -> (
      match Model_file.read json with
      | None -> Unreadable "expected an object"
      | Some (said : Model_file.t) -> (
      let text value = Option.bind value (function "" -> None | value -> Some value) in
      match Model_file.said said with
      | Some (Known Anthropic) ->
          let key =
            match (anthropic_key (), Model.key_state ~project) with
            | Missing _, Protocol.Key_available -> Kept
            | key, _ -> key
          in
          Set { provider = Anthropic { model = Option.value ~default:Model_file.anthropic_model (text said.model) }; key }
      | Some (Known Openai) -> (
          match said.brand with
          | Some brand ->
              Option.fold ~none:(Unreadable "a provider with a key needs a model")
                ~some:(fun model ->
                  let variable = Model_brand.variable brand in
                  Set
                    {
                      provider = Endpoint { base_url = Model_brand.base_url brand; model };
                      key =
                        (match (text (Sys.getenv_opt variable), Model.brand_key_state ~project brand) with
                        | Some _, _ -> In_environment variable
                        | None, Protocol.Key_available -> Kept
                        | None, Key_required -> Missing variable);
                    })
                (text said.model)
          | None ->
              Option.fold ~none:(Unreadable "an OpenAI-compatible model needs base_url and model")
                ~some:(fun (base_url, model) ->
                  Set
                    {
                      provider = Endpoint { base_url; model };
                      key =
                        (match (Sys.getenv_opt "OPENAI_API_KEY", Model.endpoint_key_state ~project) with
                        | Some key, _ when key <> "" -> In_environment "OPENAI_API_KEY"
                        | _, Protocol.Key_available -> Kept
                        | _, Key_required -> Not_needed);
                    })
                (Option.bind (text said.base_url) (fun base_url -> Option.map (fun model -> (base_url, model)) (text said.model))))
      | Some (Known Command) -> Option.fold ~none:(Unreadable "the command provider names no command") ~some:(fun command -> Set { provider = Command { command }; key = Not_needed }) (text said.command)
      | Some (Known ((Claude | Codex) as program)) -> Set { provider = Command { command = Model_file.Provider.word program }; key = Not_needed }
      | Some (Known Replay) -> Set { provider = Replay { script = Option.value ~default:"model.json" (text said.script) }; key = Not_needed }
      | Some (Unknown other) -> Unreadable ("unknown provider " ^ other)
      | None -> Unreadable "no provider"))

let to_json status =
  let told state = { state; reason = None; provider = None; base_url = None; model = None; command = None; script = None; key = None; variable = None } in
  told_to_json
    (match status with
    | Unset -> told "unset"
    | Unreadable reason -> { (told "unreadable") with reason = Some reason }
    | Set { provider; key } ->
        let ({ key; variable } : keyed) = keyed key in
        let set = { (told "set") with key = Some key; variable } in
        (match provider with
        | Anthropic { model } -> { set with provider = Some "anthropic"; model = Some model }
        | Endpoint { base_url; model } -> { set with provider = Some "openai"; base_url = Some base_url; model = Some model }
        | Command { command } -> { set with provider = Some "command"; command = Some command }
        | Replay { script } -> { set with provider = Some "replay"; script = Some (Filename.basename script) }))

let environment () = { anthropic = keyed (anthropic_key ()) }
