type next = Retry | Set_up_model | Open_log
type t = { said : string; next : next }

let of_reason reason = { said = (if String.trim reason = "" then "It failed and gave no reason." else reason); next = Retry }

let of_fault : Protocol.agent_fault -> t = function
  | Model_unreachable { fault } -> (
      match fault with
      | Command_exited { command; code } -> { said = Printf.sprintf "The model is unavailable: %s exited with %d." command code; next = Set_up_model }
      | Command_killed { command; signal } -> { said = Printf.sprintf "The model is unavailable: %s was killed by signal %d." command signal; next = Set_up_model }
      | Request_failed { report } -> { said = "The model is unavailable: " ^ report; next = Retry }
      | Answer_garbled { report } -> { said = "The model sent an answer that could not be read: " ^ report; next = Retry }
      | Api_refused { code; message } -> { said = Printf.sprintf "The model refused the request (%s): %s" code message; next = Set_up_model }
      | Replay_unmatched { cue } -> { said = Printf.sprintf "The replay has no turn for this request (%s)." cue; next = Set_up_model }
      | Replay_exhausted { cue; turn } ->
          { said = Printf.sprintf "The replay has no turn for this request: its script ran out at turn %d of %s." turn cue; next = Set_up_model }
      | Replay_for_agents_only -> { said = "The replay answers agents only, and this was not an agent's request."; next = Set_up_model })
  | Program_never_compiled _ -> { said = "Its program did not compile in 4 rounds."; next = Open_log }
  | Programs_exhausted -> { said = "It stopped after 8 programs without an answer."; next = Retry }
  | Reply_missing -> { said = "The model sent no reply."; next = Retry }
  | Hole_open { question } -> { said = "It left a question open: " ^ question; next = Retry }
  | Merge_failed { report } -> { said = "It could not branch or merge: " ^ report; next = Open_log }
  | Returned_too_often { times } -> { said = Printf.sprintf "You returned its diff %d times." times; next = Retry }
  | Run_broke { report } -> { said = "Its run broke: " ^ report; next = Open_log }

let next_name = function Retry -> "retry" | Set_up_model -> "set-up-model" | Open_log -> "open-log"
