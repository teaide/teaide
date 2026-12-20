(** What pays for a model's turns. A subscription plan answers only the person signed in to it: Anthropic's terms forbid
    routing requests through Free, Pro, Max or Ultra credentials on behalf of others, and OpenAI's Sign in with ChatGPT
    terms forbid another user's activity triggering requests to the signed-in account. Only a key may answer others. *)

(** The subscription a plan login is on. *)
type plan =
  | Claude  (** A Claude plan, signed in to Claude Code. *)
  | Chatgpt  (** A ChatGPT plan, signed in to Codex. *)
  | Program  (** A program of the person's whose account TeaIDE cannot see. *)

(** Evidence that a model may answer people other than its owner; only the readings here make one. *)
type key

type t =
  | Plan of plan  (** Answers only its owner. *)
  | Key of key  (** An API key, a gateway's or cloud provider's credential, a local model or a recording. *)

(** Whom a turn answers, and what lets it. *)
type answering =
  | Its_owner  (** The person signed in to the model, on whatever backing. *)
  | Others of key  (** Someone else, on a key. *)

(** A turn for the model's owner always runs; one for someone else only on a key, else the plan says why not. *)
val answering : t -> asker:[ `Owner | `Someone_else ] -> (answering, plan) result

(** Codex's [auth.json], as read from its folder: ChatGPT mode or tokens make a plan, API key mode or a key alone a key;
    a missing, unreadable or unknown file is a plan. *)
val of_codex_auth : string option -> t

(** Claude Code by its environment: a key only when [ANTHROPIC_API_KEY] or [ANTHROPIC_AUTH_TOKEN] is set, or
    [CLAUDE_CODE_USE_BEDROCK] or [CLAUDE_CODE_USE_VERTEX] is on; otherwise a plan. *)
val of_claude_environment : (string -> string option) -> t

(** Codex on this device: [$CODEX_HOME/auth.json], else [~/.codex/auth.json]. *)
val codex : unit -> t

(** Claude Code on this device, by this process's environment. *)
val claude : unit -> t

(** A model reached through an API with a key, a local endpoint or a recording: it runs on no one's plan. *)
val api : t

(** What the owner of a plan reads when she brings it into someone else's room. *)
val only_yours : plan -> string

(** What someone else reads when [owner]'s plan would answer them. *)
val heard_only : plan -> owner:string -> string
val owner_only : plan -> owner:string -> string
