(** Goals that real teagent agents work on. The first program of a goal is a planner that splits
    it into parts; an agent per part works in a git worktree of its own and merges what the
    person accepts into the goal's branch. Questions, diffs, consent and merge conflicts wait for
    the person in the log, and tokens count against the goal's budget. *)

type t

val create : Log.t -> session:Protocol.session_id -> project:string -> hub:Integration.Hub.t -> t
val start : t -> string -> (Protocol.goal_id, Protocol.problem) result
val stop_goal : t -> Protocol.goal_id -> (unit, Protocol.problem) result
val stop_agent : t -> Protocol.agent_id -> (unit, Protocol.problem) result
