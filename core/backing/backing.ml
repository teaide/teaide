open Jsonkit.Primitives
open Derived.Lenient

type plan = Claude | Chatgpt | Program
type key = Keyed
type t = Plan of plan | Key of key

(** How Codex says its owner signs in. *)
type mode = Chatgpt_mode [@name "chatgpt"] | Api_key_mode [@name "apikey"] [@@deriving of_json] [@@compact_variants]

(** Codex's [auth.json]. *)
type codex_auth = {
  auth_mode : Derived.Foreign.t option; [@option]
  tokens : Derived.Foreign.t Derived.Keyed.t option; [@option]
  openai_api_key : string option; [@key "OPENAI_API_KEY"] [@option]
}
[@@deriving of_json]

(** A word Claude Code reads as on in its environment. *)
type switch = One [@rename "1"] | True [@rename "true"] | Yes [@rename "yes"] | On [@rename "on"] [@@deriving enumerate, to_string]

let api = Key Keyed

type answering = Its_owner | Others of key

let answering t ~asker =
  match (asker, t) with
  | `Owner, (Plan _ | Key _) -> Ok Its_owner
  | `Someone_else, Key key -> Ok (Others key)
  | `Someone_else, Plan plan -> Error plan
let filled value = match String.length (String.trim value) with 0 -> None | _ -> Some value

let of_codex_auth text =
  match Option.map (Derived.parsed codex_auth_of_json) text with
  | None | Some (Error (`Derived _)) -> Plan Chatgpt
  | Some (Ok auth) -> (
      match (Option.map (Derived.Foreign.read mode_of_json) auth.auth_mode, auth.tokens, Option.bind auth.openai_api_key filled) with
      | Some (Ok Api_key_mode), _, _ | None, None, Some _ -> api
      | Some (Ok Chatgpt_mode | Error (`Derived _)), _, _ | None, Some _, _ | None, None, None -> Plan Chatgpt)

let of_claude_environment read =
  let given name = Option.map ignore (Option.bind (read name) filled) in
  let switched name =
    Option.bind (read name) (fun value ->
        Option.map ignore (List.find_opt (fun switch -> String.equal (string_of_switch switch) (String.lowercase_ascii (String.trim value))) all_of_switch))
  in
  Option.fold ~none:(Plan Claude) ~some:(fun () -> api)
    (List.find_map Fun.id [ given "ANTHROPIC_API_KEY"; given "ANTHROPIC_AUTH_TOKEN"; switched "CLAUDE_CODE_USE_BEDROCK"; switched "CLAUDE_CODE_USE_VERTEX" ])

let codex () =
  let folder = Option.value ~default:(Filename.concat (Option.value ~default:"" (Sys.getenv_opt "HOME")) ".codex") (Sys.getenv_opt "CODEX_HOME") in
  of_codex_auth (try Some (In_channel.with_open_bin (Filename.concat folder "auth.json") In_channel.input_all) with Sys_error _ -> None)

let claude () = of_claude_environment Sys.getenv_opt

let only_yours = function
  | Claude ->
      "Your Claude plan answers only you, so your agent takes no requests from others here. To let others ask it, sign Claude Code \
       in with an API key (Max, Ultra and Team include monthly API credits in Claude Console)."
  | Chatgpt ->
      "Your ChatGPT plan answers only you, so your agent takes no requests from others here. To let others ask it, sign Codex in with \
       an API key: codex login --with-api-key."
  | Program ->
      "TeaIDE cannot tell which account this program runs on, so your agent takes no requests from others here. To let others ask \
       it, use a model on an API key."

let heard_only plan ~owner =
  match plan with
  | Claude -> Printf.sprintf "Claude here answers only %s. %s sees your message." owner owner
  | Chatgpt -> Printf.sprintf "Codex here answers only %s. %s sees your message." owner owner
  | Program -> Printf.sprintf "The agent here answers only %s. %s sees your message." owner owner

let owner_only plan ~owner =
  match plan with
  | Claude -> Printf.sprintf "This model runs on %s’s Claude plan, which answers only %s. It answers others once %s signs Claude Code in with an API key." owner owner owner
  | Chatgpt -> Printf.sprintf "This model runs on %s’s ChatGPT plan, which answers only %s. It answers others once %s signs Codex in with an API key." owner owner owner
  | Program -> Printf.sprintf "This model runs on a program of %s’s whose account TeaIDE cannot see, so it answers only %s." owner owner
