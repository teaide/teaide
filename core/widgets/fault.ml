type next = Retry | Set_up_model | Open_log
type t = { said : string; next : next }

let of_reason reason = { said = (if String.trim reason = "" then "It failed and gave no reason." else reason); next = Retry }

(** The programs that answer on the person's plan, by the names people know them. *)
type runtime = Claude_code [@rename "Claude Code"] | Codex [@rename "Codex"] [@@deriving to_string]

let of_fault : Protocol.agent_fault -> t = function
  | Model_unreachable { fault } -> (
      let named runtime = string_of_runtime (match (runtime : Protocol.brought_runtime) with Runtime_claude_code -> Claude_code | Runtime_codex -> Codex) in
      match fault with
      | Command_exited { command; code; said } -> { said = Printf.sprintf "The model is unavailable: %s exited with %d%s" command code (Option.fold ~none:"." ~some:(fun said -> ": " ^ said) said); next = Set_up_model }
      | Command_killed { command; signal } -> { said = Printf.sprintf "The model is unavailable: %s was killed by signal %d." command signal; next = Set_up_model }
      | Request_failed { report } -> { said = "The model is unavailable: " ^ report; next = Retry }
      | Answer_garbled { report } -> { said = "The model sent an answer that could not be read: " ^ report; next = Retry }
      | Api_refused { message; _ } -> { said = "The model refused the request: " ^ message; next = Set_up_model }
      | Declined _ -> { said = "The model declined to answer."; next = Set_up_model }
      | Usage_limit { runtime; resets } ->
          {
            said =
              named runtime ^ "'s usage limit is reached. "
              ^ Option.fold ~none:"Choose another model to keep going." ~some:(fun resets -> "It resets at " ^ resets ^ ".") resets;
            next = Set_up_model;
          }
      | Signed_out { runtime } -> { said = Printf.sprintf "%s is signed out. Sign in to %s again, then send your message again." (named runtime) (named runtime); next = Set_up_model }
      | Runtime_missing { runtime } -> { said = Printf.sprintf "%s is not installed on the machine this runs on. Install it there, or choose another model." (named runtime); next = Set_up_model }
      | Runtime_outdated { runtime; version; needed } ->
          {
            said = Printf.sprintf "%s %s is too old for this model, which needs %s or newer. Update %s on the machine this runs on, or choose another model." (named runtime) version needed (named runtime);
            next = Set_up_model;
          }
      | Runtime_closed { runtime; version; code; said } ->
          {
            said =
              Printf.sprintf "%s%s closed before it answered%s" (named runtime)
                (Option.fold ~none:"" ~some:(fun version -> " " ^ version) version)
                (match (said, code) with
                | [], Some code -> Printf.sprintf ", with exit code %d and no reason." code
                | [], None -> ": the machine it runs on stopped it."
                | said, _ -> ": " ^ String.concat "\n" said);
            next = Set_up_model;
          }
      | Overloaded -> { said = "The model's servers are busy. Try again in a minute."; next = Retry }
      | Provider_failed { message } -> { said = Option.fold ~none:"The model failed and gave no reason." ~some:(fun message -> "The model failed: " ^ message) message; next = Retry }
      | Replay_unmatched _ | Replay_exhausted _ ->
          { said = "The replay has no turn for this request. Choose a live model to try it."; next = Set_up_model }
      | Replay_for_agents_only -> { said = "The replay answers agents only, and this was not an agent's request."; next = Set_up_model }
      | Helper_on_plan -> { said = Model.helpers_need_key; next = Set_up_model })
  | Program_never_compiled _ -> { said = "Its program did not compile in 4 rounds."; next = Open_log }
  | Programs_exhausted -> { said = "It stopped after 8 programs without an answer."; next = Retry }
  | Reply_missing -> { said = "The model sent no reply."; next = Retry }
  | Hole_open { question } -> { said = "It left a question open: " ^ question; next = Retry }
  | Merge_failed { report } -> { said = "It could not branch or merge: " ^ report; next = Open_log }
  | Returned_too_often { times } -> { said = Printf.sprintf "You returned its diff %d times." times; next = Retry }
  | Run_broke { report } -> { said = "Its run broke: " ^ report; next = Open_log }

let next_name = function Retry -> "retry" | Set_up_model -> "set-up-model" | Open_log -> "open-log"
