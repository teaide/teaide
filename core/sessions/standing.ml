type turn = { number : int; text : string; target : Protocol.follow_target; agents : Protocol.agent_id list; diffs : Protocol.diff_id list }

type standing = Starting | Running | Needs_you of int | Ended of Protocol.goal_ending
type settled = { turn : turn; ending : Protocol.goal_ending }
type t = { goal : Protocol.goal_id; latest : turn; standing : standing; earlier : settled list }
type followable = { session : t; next : int }
type rewindable = { from : t; dropped : turn; back : settled }
type refusal = Unknown | Still_running | Opening_only

(** How far the latest turn got. *)
type phase = Written | Live | Over of Protocol.goal_ending

(** The fold's state: the turns so far, the latest turn's phase, and what waits for the person, by key, with its agent. *)
type folded = {
  latest : turn;
  phase : phase;
  earlier : settled list;
  waiting : (string * Protocol.agent_id) list;
  written : (string * Protocol.agent_id) list;  (** Diffs already in the checkout, by key, with their agent: a merge conflict waits on them. *)
}

let of_events goal events =
  let mine (folded : folded) agent =
    List.exists (fun known -> known = agent) folded.latest.agents
    || List.exists (fun (settled : settled) -> List.exists (fun known -> known = agent) settled.turn.agents) folded.earlier
  in
  let waits folded key agent = Some { folded with waiting = (key, agent) :: List.remove_assoc key folded.waiting } in
  let settles folded key = Some { folded with waiting = List.remove_assoc key folded.waiting } in
  let leaves folded agent = Some { folded with waiting = List.filter (fun (_, waiting) -> waiting <> agent) folded.waiting } in
  let step (found : folded option) (event : Protocol.event) =
    match (found, event.body) with
    | None, Goal_created created when created.goal = goal ->
        Some { latest = { number = 0; text = created.text; target = To_goal; agents = []; diffs = [] }; phase = Written; earlier = []; waiting = []; written = [] }
    | None, _ -> None
    | Some folded, (Goal_launched { goal = launched; _ } | Goal_budget_raised { goal = launched; _ }) when launched = goal -> Some { folded with phase = Live }
    | Some folded, Goal_ended ended when ended.goal = goal -> Some { folded with phase = Over ended.ending; waiting = [] }
    | Some folded, Goal_followed followed when followed.goal = goal ->
        let ending = match folded.phase with Over ending -> ending | Written | Live -> Protocol.Stopped in
        Some
          {
            latest = { number = followed.turn; text = followed.text; target = followed.target; agents = []; diffs = [] };
            phase = Live;
            earlier = { turn = folded.latest; ending } :: folded.earlier;
            waiting = [];
            written = folded.written;
          }
    | Some ({ earlier = back :: rest; _ } as folded), Goal_rewound rewound when rewound.goal = goal && rewound.turn = folded.latest.number ->
        Some { folded with latest = back.turn; phase = Over back.ending; earlier = rest; waiting = [] }
    | Some folded, Agent_spawned spawned when spawned.goal = goal ->
        Some { folded with latest = { folded.latest with agents = folded.latest.agents @ [ spawned.agent ] } }
    | Some folded, Diff_staged { diff; author = By_agent agent; _ } when mine folded agent ->
        let (Protocol.Diff_id key) = diff in
        Option.map
          (fun (waiting : folded) -> { waiting with latest = { waiting.latest with diffs = waiting.latest.diffs @ [ diff ] } })
          (waits folded ("d:" ^ key) agent)
    | Some folded, (Diff_accepted { diff = Diff_id key } | Diff_returned { diff = Diff_id key; _ } | Diff_rejected { diff = Diff_id key }) -> settles folded ("d:" ^ key)
    | Some folded, Diff_applied { diff = Diff_id key; _ } ->
        Option.fold ~none:found
          ~some:(fun agent -> Some { folded with waiting = List.remove_assoc ("d:" ^ key) folded.waiting; written = ("d:" ^ key, agent) :: folded.written })
          (List.assoc_opt ("d:" ^ key) folded.waiting)
    | Some folded, Decision_asked { decision = Decision_id key; agent; _ } when mine folded agent -> waits folded ("q:" ^ key) agent
    | Some folded, Decision_answered { decision = Decision_id key; _ } -> settles folded ("q:" ^ key)
    | Some folded, Consent_asked { consent = Consent_id key; asker = For_agent agent; _ } when mine folded agent -> waits folded ("c:" ^ key) agent
    | Some folded, Consent_answered { consent = Consent_id key; _ } -> settles folded ("c:" ^ key)
    | Some folded, Merge_conflicted { diff = Diff_id key; goal = conflicted; _ } when conflicted = goal ->
        Option.fold ~none:found
          ~some:(fun (_, agent) -> waits folded ("m:" ^ key) agent)
          (List.find_opt (fun (waiting, _) -> waiting = "d:" ^ key) (folded.waiting @ folded.written))
    | Some folded, Merge_resolved { diff = Diff_id key; _ } -> settles folded ("m:" ^ key)
    | Some folded, (Agent_finished { agent; _ } | Agent_failed { agent; _ } | Agent_faulted { agent; _ } | Agent_stopped { agent; _ }) when mine folded agent ->
        leaves folded agent
    | Some _, _ -> found
  in
  Option.map
    (fun (folded : folded) ->
      {
        goal;
        latest = folded.latest;
        earlier = folded.earlier;
        standing =
          (match (folded.phase, folded.waiting) with
          | Written, _ -> Starting
          | Live, [] -> Running
          | Live, waiting -> Needs_you (List.length waiting)
          | Over ending, _ -> Ended ending);
      })
    (List.fold_left step None events)

let followable : t option -> (followable, refusal) result = function
  | None -> Error Unknown
  | Some ({ standing = Ended _; _ } as session) -> Ok { session; next = 1 + List.fold_left (fun top (settled : settled) -> max top settled.turn.number) session.latest.number session.earlier }
  | Some { standing = Starting | Running | Needs_you _; _ } -> Error Still_running

let rewindable : t option -> (rewindable, refusal) result = function
  | None -> Error Unknown
  | Some { standing = Starting | Running | Needs_you _; _ } -> Error Still_running
  | Some { earlier = []; _ } -> Error Opening_only
  | Some ({ earlier = back :: _; standing = Ended _; _ } as from) -> Ok { from; dropped = from.latest; back }

let turns (t : t) = List.rev (t.latest :: List.map (fun (settled : settled) -> settled.turn) t.earlier)
