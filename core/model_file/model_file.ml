open Jsonkit.Primitives
open Derived.Lenient

type t = {
  profiles : Protocol.configured_model list option; [@option] [@drop_default]
  provider : string option; [@option] [@drop_default]
  brand : Protocol.model_brand option; [@option] [@drop_default]
  base_url : string option; [@option] [@drop_default]
  model : string option; [@option] [@drop_default]
  effort : string option; [@option] [@drop_default]
  script : string option; [@option] [@drop_default]
  command : string option; [@option] [@drop_default]
  args : string list option; [@option] [@drop_default]
  output : string option; [@option] [@drop_default]
}
[@@deriving json]

let anthropic_model = "claude-opus-5-6"
let empty = { profiles = None; provider = None; brand = None; base_url = None; model = None; effort = None; script = None; command = None; args = None; output = None }
let own = [ "profiles"; "provider"; "brand"; "base_url"; "model"; "effort"; "script"; "command"; "args"; "output" ]
let read json = Result.to_option (Derived.read of_json (Older.value Older.model_settings json))

module Provider = struct
  type t =
    | Codex [@name "codex"]
    | Claude [@name "claude"]
    | Anthropic [@name "anthropic"]
    | Openai [@name "openai"]
    | Command [@name "command"]
    | Replay [@name "replay"]
  [@@deriving json] [@@compact_variants]

  type said = Known of t | Unknown of string

  let said word = Option.fold ~none:(Unknown word) ~some:(fun known -> Known known) (Derived.Word.read of_json word)
  let word provider = Derived.Word.said to_json provider
end

let provider : Protocol.configured_model -> Provider.t = function
  | Codex_model _ -> Codex
  | Claude_model _ -> Claude
  | Anthropic_model _ -> Anthropic
  | Brand_model _ | Openai_model _ -> Openai
  | Command_model _ -> Command
  | Replay_model _ -> Replay

let said file = Option.map Provider.said file.provider

type source = Codex | Claude | Anthropic | Brand of Protocol.model_brand | Address | Command | Replay [@@deriving eq]

let source : Protocol.configured_model -> source = function
  | Codex_model _ -> Codex
  | Claude_model _ -> Claude
  | Anthropic_model _ -> Anthropic
  | Brand_model { brand; _ } -> Brand brand
  | Openai_model _ -> Address
  | Command_model _ -> Command
  | Replay_model _ -> Replay

let offered (build : Build.t) (choice : Protocol.configured_model) =
  match (build, choice) with
  | Release, Replay_model _ -> Error "Replay is only in development builds."
  | (Release | Development _), (Codex_model _ | Claude_model _ | Anthropic_model _ | Brand_model _ | Openai_model _ | Command_model _ | Replay_model _) -> Ok choice

let in_build (build : Build.t) file =
  match (build, said file) with
  | Release, Some (Known Replay) -> None
  | (Release | Development _), (Some (Known (Codex | Claude | Anthropic | Openai | Command | Replay) | Unknown _) | None) -> Some file

let of_choice choice =
  let chosen = { empty with provider = Some (Provider.word (provider choice)) } in
  match choice with
  | Codex_model { model; effort } -> { chosen with model = Some model; effort = Some effort }
  | Claude_model { model } | Anthropic_model { model } -> { chosen with model = Some model }
  | Brand_model { brand; model } -> { chosen with brand = Some brand; model = Some model }
  | Openai_model { base_url; model } -> { chosen with base_url = Some base_url; model = Some model }
  | Command_model { command; args } -> { chosen with command = Some command; args = Some args }
  | Replay_model { script } -> { chosen with script = Some script }
