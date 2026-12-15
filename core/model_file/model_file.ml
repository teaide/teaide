open Jsonkit.Primitives
open Derived.Lenient

type t = {
  profiles : Protocol.configured_model list option; [@option] [@drop_default]
  provider : string option; [@option] [@drop_default]
  base_url : string option; [@option] [@drop_default]
  model : string option; [@option] [@drop_default]
  effort : string option; [@option] [@drop_default]
  script : string option; [@option] [@drop_default]
  command : string option; [@option] [@drop_default]
  args : string list option; [@option] [@drop_default]
  output : string option; [@option] [@drop_default]
}
[@@deriving json]

let empty = { profiles = None; provider = None; base_url = None; model = None; effort = None; script = None; command = None; args = None; output = None }
let own = [ "profiles"; "provider"; "base_url"; "model"; "effort"; "script"; "command"; "args"; "output" ]
let read json = Result.to_option (Derived.read of_json (Older.value Older.model_settings json))

let provider : Protocol.configured_model -> string = function
  | Codex_model _ -> "codex"
  | Claude_model _ -> "claude"
  | Anthropic_model _ -> "anthropic"
  | Openai_model _ -> "openai"
  | Replay_model _ -> "replay"

let of_choice choice =
  let chosen = { empty with provider = Some (provider choice) } in
  match choice with
  | Codex_model { model; effort } -> { chosen with model = Some model; effort = Some effort }
  | Claude_model { model } | Anthropic_model { model } -> { chosen with model = Some model }
  | Openai_model { base_url; model } -> { chosen with base_url = Some base_url; model = Some model }
  | Replay_model { script } -> { chosen with script = Some script }
