open Jsonkit.Primitives

type ask = { by : Person.t option; at : float; words : string }
type turns = { step : Protocol.turn_step option; model : string; turns : int }
type writer = { agent : string; title : string; turns : turns list }

type origin =
  | Agent_written of { goal : string; ask : ask; author : writer; above : writer list; branch : string option }
  | Person_written
  | Widget_written of { widget : string }

type lines = Counted of { added : int; removed : int } | Not_shown
type file = { path : string; lines : lines }
type check_kind = Test | Command
type check = { agent : string; command : string; code : int; kind : check_kind; at : float }
type note = { agent : string; note : Protocol.agent_note }
type steering = Plain | Steered of string list
type answer = Unanswered | Answered of { grant : Protocol.grant; by : Person.t option; at : float }
type consent = { id : string; agent : string; what : string; reach : Protocol.call_reach option; steering : steering; answer : answer }
type absence = Asker_unknown | Written_by_a_person | Written_by_a_widget | No_approval | Only_insiders of Person.t list
type independence = Independent of Independent.t | Absent of absence
type rollback = Available of string | Used of { command : string; change : string; commit : string; at : float }
type outcome = Waiting | Accepted | Returned of string | Merged of { commit : string; at : float; rollback : rollback }

type t = {
  change : string;
  claim : string;
  staged : float;
  origin : origin;
  files : file list;
  checks : check list;
  notes : note list;
  consents : consent list;
  operators : Person.t list;
  rulings : Ruling.t list;
  independence : independence;
  outcome : outcome;
  cites : int list;
}

(** An [agent.spawned] event as the record needs it. *)
type spawn = { key : string; goal : Protocol.goal_id; parent : Protocol.agent_id option; title : string }

type issued = { command : string option [@option] } [@@deriving of_json]

let of_events (events : Protocol.event list) =
  let counted before after =
    let lines text =
      let trimmed = match String.ends_with ~suffix:"\n" text with true -> String.sub text 0 (String.length text - 1) | false -> text in
      match text with "" -> [||] | _ -> Array.of_list (String.split_on_char '\n' trimmed)
    in
    let old = lines before and fresh = lines after in
    let rec lead at = match at < Array.length old && at < Array.length fresh && String.equal old.(at) fresh.(at) with true -> lead (at + 1) | false -> at in
    let first = lead 0 in
    let rec trail at =
      match at < Array.length old - first && at < Array.length fresh - first && String.equal old.(Array.length old - 1 - at) fresh.(Array.length fresh - 1 - at) with
      | true -> trail (at + 1)
      | false -> at
    in
    let last = trail 0 in
    let n = Array.length old - first - last and m = Array.length fresh - first - last in
    let common =
      match n * m <= 4_000_000 with
      | false -> 0
      | true ->
          let previous = Array.make (m + 1) 0 and current = Array.make (m + 1) 0 in
          for i = 1 to n do
            for j = 1 to m do
              current.(j) <- (match String.equal old.(first + i - 1) fresh.(first + j - 1) with true -> previous.(j - 1) + 1 | false -> max previous.(j) current.(j - 1))
            done;
            Array.blit current 0 previous 0 (m + 1)
          done;
          previous.(m)
    in
    Counted { added = m - common; removed = n - common } in
  let tested command =
    let words =
      List.filter (fun word -> word <> "")
        (String.split_on_char ' ' (String.map (function '\t' | '\n' | ';' | '&' | '|' | '(' | ')' -> ' ' | c -> c) (String.lowercase_ascii command)))
    in
    let rec pairs = function first :: (second :: _ as rest) -> (first, second) :: pairs rest | [ _ ] | [] -> [] in
    let runners = [ "pytest"; "jest"; "vitest"; "mocha"; "rspec"; "phpunit"; "ctest"; "tox"; "nox"; "@runtest" ] in
    let verbs =
      [
        ("dune", "test"); ("dune", "runtest"); ("npm", "test"); ("yarn", "test"); ("pnpm", "test"); ("bun", "test"); ("deno", "test"); ("cargo", "test");
        ("go", "test"); ("make", "test"); ("make", "check"); ("mix", "test"); ("mvn", "test"); ("gradle", "test"); ("node", "--test"); ("swift", "test");
        ("dotnet", "test");
      ]
    in
    let named = List.map Filename.basename words in
    match (List.exists (fun word -> List.mem word runners) named, List.exists (fun pair -> List.mem pair verbs) (pairs named)) with
    | false, false -> Command
    | true, _ | _, true -> Test in
  let found pick within = List.filter_map (fun (event : Protocol.event) -> Option.map (fun value -> (event, value)) (pick event.body)) within in
  let first pick within = List.find_map (fun (event : Protocol.event) -> Option.map (fun value -> (event, value)) (pick event.body)) within in
  let seqs pairs = List.map (fun ((event : Protocol.event), _) -> event.seq) pairs in
  let after seq = List.filter (fun (event : Protocol.event) -> event.seq > seq) events in
  let spawn agent =
    first
      (function
        | Protocol.Agent_spawned { agent = Agent_id key; goal; parent; task; title; role = _ } when String.equal key agent ->
            Some { key; goal; parent; title = Option.value ~default:task title }
        | _ -> None)
      events
  in
  let derive (staged : Protocol.event) diff (author : Protocol.author) claim (hunks : Protocol.hunk list) (unshown : Protocol.unshown_file list) =
    let earlier = List.filter (fun (event : Protocol.event) -> event.seq < staged.seq) events in
    let files =
      List.map
        (fun path ->
          {
            path;
            lines =
              List.fold_left
                (fun lines (hunk : Protocol.hunk) ->
                  match (lines, String.equal hunk.file path, counted hunk.before hunk.after) with
                  | Counted known, true, Counted more -> Counted { added = known.added + more.added; removed = known.removed + more.removed }
                  | lines, _, _ -> lines)
                (Counted { added = 0; removed = 0 })
                hunks;
          })
        (List.sort_uniq String.compare (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks))
      @ List.map (fun (file : Protocol.unshown_file) -> { path = file.file; lines = Not_shown }) unshown
    in
    let rulings = List.filter_map (fun event -> Option.bind (Ruling.of_event event) (fun (ruled, ruling) -> match String.equal ruled diff with true -> Some ruling | false -> None)) events in
    let settled =
      found
        (function
          | Protocol.Diff_accepted { diff = Diff_id key } when String.equal key diff -> Some `Accepted
          | Diff_returned { diff = Diff_id key; note } when String.equal key diff -> Some (`Returned note)
          | Diff_merged { diff = Diff_id key; commit; _ } when String.equal key diff -> Some (`Merged commit)
          | _ -> None)
        events
    in
    let merge = List.find_map (function (event, `Merged commit) -> Some (event, commit) | _, (`Accepted | `Returned _) -> None) settled in
    let cutoff = Option.fold ~none:max_int ~some:(fun ((event : Protocol.event), _) -> event.seq) merge in
    let undone =
      Option.bind merge (fun ((merged : Protocol.event), _) ->
          let inverse (others : Protocol.hunk list) =
            List.length others = List.length hunks
            && List.for_all
                 (fun (hunk : Protocol.hunk) ->
                   List.exists (fun (other : Protocol.hunk) -> String.equal other.file hunk.file && String.equal other.before hunk.after && String.equal other.after hunk.before) others)
                 hunks
          in
          List.find_map
            (fun ((undo : Protocol.event), (key, others)) ->
              match (hunks, inverse others) with
              | _ :: _, true ->
                  first (function Protocol.Diff_merged { diff = Diff_id merged_key; commit; _ } when String.equal merged_key key -> Some (key, commit) | _ -> None) (after undo.seq)
                  |> Option.map (fun ((later : Protocol.event), (key, commit)) -> (undo, later, key, commit))
              | [], _ | _, false -> None)
            (found (function Protocol.Diff_staged { diff = Diff_id key; hunks = others; _ } -> Some (key, others) | _ -> None) (after merged.seq)))
    in
    let outcome =
      Option.fold
        ~none:(List.fold_left (fun known (_, settling) -> match settling with `Accepted -> Accepted | `Returned note -> Returned note | `Merged _ -> known) Waiting settled)
        ~some:(fun ((merged : Protocol.event), commit) ->
          let command = "git revert " ^ commit in
          Merged
            {
              commit;
              at = merged.ts;
              rollback =
                Option.fold ~none:(Available command)
                  ~some:(fun ((_ : Protocol.event), (later : Protocol.event), change, undo) -> Used { command; change; commit = undo; at = later.ts })
                  undone;
            })
        merge
    in
    let in_force =
      List.fold_left
        (fun latest (ruling : Ruling.t) ->
          match ruling.seq < cutoff with
          | true -> List.filter (fun (known : Ruling.t) -> not (String.equal known.by.handle ruling.by.handle)) latest @ [ ruling ]
          | false -> latest)
        [] rulings
    in
    let assemble ~origin ~checks ~notes ~consents ~operators ~cited =
      {
        change = diff;
        claim;
        staged = staged.ts;
        origin;
        files;
        checks;
        notes;
        consents;
        operators;
        rulings;
        independence =
          (match origin with
          | Person_written -> Absent Written_by_a_person
          | Widget_written _ -> Absent Written_by_a_widget
          | Agent_written { ask = { by = None; _ }; _ } -> Absent Asker_unknown
          | Agent_written { ask = { by = Some asker; _ }; _ } ->
              Option.fold
                ~none:
                  (match List.filter_map (fun (ruling : Ruling.t) -> match ruling.verdict with Approves -> Some ruling.by | Asks_changes _ -> None) in_force with
                  | [] -> Absent No_approval
                  | insiders -> Absent (Only_insiders insiders))
                ~some:(fun proof -> Independent proof)
                (List.find_map (Independent.of_ruling ~asker ~operators) in_force));
        outcome;
        cites =
          List.sort_uniq Int.compare
            ((staged.seq :: cited)
            @ List.map (fun (ruling : Ruling.t) -> ruling.seq) rulings
            @ seqs settled
            @ Option.fold ~none:[] ~some:(fun ((undo : Protocol.event), (later : Protocol.event), _, _) -> [ undo.seq; later.seq ]) undone);
      }
    in
    match author with
    | By_person -> Some (assemble ~origin:Person_written ~checks:[] ~notes:[] ~consents:[] ~operators:[] ~cited:[])
    | By_widget (Widget_id widget) -> Some (assemble ~origin:(Widget_written { widget }) ~checks:[] ~notes:[] ~consents:[] ~operators:[] ~cited:[])
    | By_agent (Agent_id agent) ->
        Option.bind (spawn agent) (fun ((_, (authored : spawn)) as spawned) ->
            Option.map
              (fun ((created : Protocol.event), words) ->
                let rec chain known (((event : Protocol.event), (spawned : spawn)) as link) =
                  match List.exists (fun ((seen : Protocol.event), _) -> seen.seq = event.seq) known with
                  | true -> known
                  | false ->
                      let known = known @ [ link ] in
                      Option.fold ~none:known ~some:(fun above -> chain known above) (Option.bind spawned.parent (fun (Protocol.Agent_id parent) -> spawn parent))
                in
                let agents = chain [] spawned in
                let asked = first (function Protocol.Goal_asked { goal; by; name } when goal = authored.goal -> Some { Person.handle = by; name } | _ -> None) events in
                let launched = first (function Protocol.Goal_launched { goal; branch; model; _ } when goal = authored.goal -> Some (branch, model) | _ -> None) events in
                let fallback = Option.fold ~none:"unknown" ~some:(fun (_, (_, model)) -> model) launched in
                let writers =
                  List.map
                    (fun ((_ : Protocol.event), (spawned : spawn)) ->
                      let ticks =
                        found
                          (function
                            | Protocol.Budget_tick { agent = Agent_id ticked; model; step; _ } when String.equal ticked spawned.key -> Some (step, Option.value ~default:fallback model)
                            | _ -> None)
                          events
                      in
                      let same step model (turn : turns) = turn.step = step && String.equal turn.model model in
                      ( {
                          agent = spawned.key;
                          title = spawned.title;
                          turns =
                            List.fold_left
                              (fun known (_, (step, model)) ->
                                Option.fold
                                  ~none:(known @ [ { step; model; turns = 1 } ])
                                  ~some:(fun _ -> List.map (fun (turn : turns) -> match same step model turn with true -> { turn with turns = turn.turns + 1 } | false -> turn) known)
                                  (List.find_opt (same step model) known))
                              [] ticks;
                        },
                        seqs ticks ))
                    agents
                in
                let keys = List.map (fun ((_ : Protocol.event), (spawned : spawn)) -> spawned.key) agents in
                let operated =
                  found
                    (function
                      | Protocol.Wheel_taken { goal; by } when goal = authored.goal -> Some [ Person.of_steerer by ]
                      | Wheel_handed { goal; by; holder } when goal = authored.goal -> Some [ Person.of_steerer by; Person.of_steerer holder ]
                      | Wheel_interjected { goal; by; _ } when goal = authored.goal -> Some [ Person.of_steerer by ]
                      | Session_set { goal; by; _ } when goal = authored.goal -> Some [ { Person.handle = by; name = by } ]
                      | _ -> None)
                    (List.filter (fun (event : Protocol.event) -> event.seq < cutoff) events)
                in
                let operators =
                  List.fold_left
                    (fun known (person : Person.t) ->
                      Option.fold ~none:(known @ [ person ]) ~some:(fun _ -> known) (List.find_opt (fun (other : Person.t) -> String.equal other.handle person.handle) known))
                    [] (List.concat_map snd operated)
                in
                let previous =
                  List.fold_left
                    (fun latest (event : Protocol.event) ->
                      match event.body with Diff_staged { author = By_agent (Agent_id other); _ } when String.equal other agent -> Some event | _ -> latest)
                    None earlier
                in
                let floor = Option.fold ~none:0 ~some:(fun (event : Protocol.event) -> event.seq) previous in
                let ran =
                  found
                    (function Protocol.Agent_ran { agent = Agent_id ran; command; code } when String.equal ran agent -> Some (command, code) | _ -> None)
                    (List.filter (fun (event : Protocol.event) -> event.seq > floor) earlier)
                in
                let noted =
                  found
                    (function Protocol.Agent_noted { agent = Agent_id noted; notes } when List.mem noted keys -> Some (noted, notes) | _ -> None)
                    (List.filter (fun (event : Protocol.event) -> event.seq > floor) earlier)
                in
                let asked_for =
                  found
                    (function
                      | Protocol.Consent_asked { consent = Consent_id id; asker = For_agent (Agent_id asker); call; steered; reach; _ } when List.mem asker keys ->
                          Some (id, asker, call, steered, reach)
                      | _ -> None)
                    earlier
                in
                let consents =
                  List.map
                    (fun ((event : Protocol.event), (id, asker, (call : Protocol.consent_call), (steered : Protocol.steering option), reach)) ->
                      let answered =
                        first (function Protocol.Consent_answered { consent = Consent_id key; grant; by } when String.equal key id -> Some (grant, by) | _ -> None) (after event.seq)
                      in
                      ( Option.fold ~none:[] ~some:(fun ((later : Protocol.event), _) -> [ later.seq ]) answered,
                        {
                          id;
                          agent = asker;
                          what =
                            (match call with
                            | Integration_call { integration; tool; arguments } ->
                                Option.fold ~none:(integration ^ "." ^ tool)
                                  ~some:(fun command -> integration ^ "." ^ tool ^ ": " ^ command)
                                  (Option.bind (Result.to_option (Derived.read issued_of_json arguments)) (fun (issued : issued) -> issued.command))
                            | Command_call { title; choices; _ } -> String.concat " " (title :: choices)
                            | Teagent_question { question } -> question
                            | App_rights { title; rights; _ } -> title ^ " asks for " ^ String.concat ", " rights
                            | Toolchain_switch { switch; _ } -> "use opam switch " ^ switch
                            | Microphone_call _ -> "record one clip from the microphone"
                            | App_install { title; version; rights; _ } -> "install " ^ title ^ " " ^ version ^ ", which asks for " ^ String.concat ", " rights);
                          reach;
                          steering = Option.fold ~none:Plain ~some:(fun (steering : Protocol.steering) -> Steered steering.by) steered;
                          answer =
                            Option.fold ~none:Unanswered
                              ~some:(fun ((later : Protocol.event), (grant, by)) -> Answered { grant; by = Option.map Person.of_steerer by; at = later.ts })
                              answered;
                        } ))
                    asked_for
                in
                assemble
                  ~origin:
                    (Agent_written
                       {
                         goal = (let (Protocol.Goal_id goal) = authored.goal in goal);
                         ask = { by = Option.map snd asked; at = created.ts; words };
                         author = fst (List.hd writers);
                         above = List.map fst (List.tl writers);
                         branch = Option.map (fun (_, (branch, _)) -> branch) launched;
                       })
                  ~checks:(List.map (fun ((event : Protocol.event), (command, code)) -> { agent; command; code; kind = tested command; at = event.ts }) ran)
                  ~notes:(List.concat_map (fun (_, (agent, notes)) -> List.map (fun note -> { agent; note }) notes) noted)
                  ~consents:(List.map snd consents) ~operators
                  ~cited:
                    ((created.seq :: seqs agents)
                    @ List.concat_map snd writers
                    @ seqs (Option.to_list asked)
                    @ seqs (Option.to_list launched)
                    @ seqs operated
                    @ Option.fold ~none:[] ~some:(fun (event : Protocol.event) -> [ event.seq ]) previous
                    @ seqs ran @ seqs noted @ seqs asked_for
                    @ List.concat_map fst consents))
              (first (function Protocol.Goal_created { goal; text } when goal = authored.goal -> Some text | _ -> None) events))
  in
  List.filter_map
    (fun (event : Protocol.event) ->
      match event.body with
      | Diff_staged { diff = Diff_id diff; author; claim; hunks; unshown } -> derive event diff author claim hunks (Option.value ~default:[] unshown)
      | _ -> None)
    events

let time t = match t.outcome with Merged { at; _ } -> at | Waiting | Accepted | Returned _ -> t.staged

module Wire = struct
  type moment = { at : string; ts : float } [@@deriving to_json]
  type turns = { step : string option; model : string; turns : int } [@@deriving to_json]
  type writer = { agent : string; title : string; turns : turns list } [@@deriving to_json]
  type ask = { by : Derived.Foreign.t option; at : string; ts : float; words : string } [@@deriving to_json]
  type agent = { written_by : string; goal : string; ask : ask; author : writer; above : writer list; branch : string option } [@@deriving to_json]
  type widget = { written_by : string; widget : string option; [@option] [@drop_default] } [@@deriving to_json]
  type file = { path : string; added : int option; removed : int option } [@@deriving to_json]
  type check = { agent : string; command : string; code : int; kind : string; at : string; ts : float } [@@deriving to_json]

  type note = {
    agent : string;
    note : string;
    path : string option; [@option] [@drop_default]
    glob : string option; [@option] [@drop_default]
    why : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type answer = { grant : string; by : Derived.Foreign.t option; at : string; ts : float } [@@deriving to_json]
  type consent = { consent : string; agent : string; what : string; reach : string option; steered_by : string list option; answer : answer option } [@@deriving to_json]
  type independent = { independent : Derived.Foreign.t } [@@deriving to_json]
  type absent = { absent : string; insiders : Derived.Foreign.t list } [@@deriving to_json]
  type reversal = { change : string; commit : string; at : string; ts : float } [@@deriving to_json]
  type rollback = { command : string; used : reversal option } [@@deriving to_json]
  type merged = { state : string; commit : string; at : string; ts : float; rollback : rollback } [@@deriving to_json]
  type standing = { state : string; note : string option; [@option] [@drop_default] } [@@deriving to_json]

  type record = {
    change : string;
    claim : string;
    staged : moment;
    origin : Derived.Foreign.t;
    files : file list;
    checks : check list;
    notes : note list option; [@option] [@drop_default]
    consents : consent list;
    operators : Derived.Foreign.t list;
    rulings : Derived.Foreign.t list;
    independence : Derived.Foreign.t;
    outcome : Derived.Foreign.t;
  }
  [@@deriving to_json]
end

let to_json t =
  let iso time =
    let at = Unix.gmtime time in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
  in
  let person person = Derived.Foreign.taken (Person.to_json person) in
  let writer (writer : writer) : Wire.writer =
    let turns =
      List.map
        (fun (turn : turns) ->
          let step =
            Option.map
              (function
                | Protocol.Planner_turn -> "planner"
                | Part_turn -> "part"
                | Maker_turn -> "maker"
                | Critic_turn -> "critic"
                | Arranger_turn -> "arranger"
                | Question_turn -> "question")
              turn.step
          in
          { Wire.step; model = turn.model; turns = turn.turns })
        writer.turns
    in
    { agent = writer.agent; title = writer.title; turns }
  in
  let origin =
    Derived.Foreign.of_json
      (match t.origin with
      | Person_written -> Wire.widget_to_json { written_by = "person"; widget = None }
      | Widget_written { widget } -> Wire.widget_to_json { written_by = "widget"; widget = Some widget }
      | Agent_written { goal; ask; author; above; branch } ->
          Wire.agent_to_json
            {
              written_by = "agent"; goal;
              ask = { by = Option.map person ask.by; at = iso ask.at; ts = ask.at; words = ask.words };
              author = writer author; above = List.map writer above; branch;
            })
  in
  let files =
    List.map
      (fun (file : file) ->
        let added, removed = match file.lines with Counted { added; removed } -> (Some added, Some removed) | Not_shown -> (None, None) in
        { Wire.path = file.path; added; removed })
      t.files
  in
  let checks =
    List.map
      (fun (check : check) ->
        {
          Wire.agent = check.agent; command = check.command; code = check.code;
          kind = (match check.kind with Test -> "test" | Command -> "command"); at = iso check.at; ts = check.at;
        })
      t.checks
  in
  let notes =
    List.map
      (fun ({ agent; note } : note) ->
        match note with
        | Note_dotted { path } -> { Wire.agent; note = "dotted"; path = Some path; glob = None; why = None }
        | Note_ignored { path } -> { Wire.agent; note = "ignored"; path = Some path; glob = None; why = None }
        | Note_cut { glob; why } -> { Wire.agent; note = "cut"; path = None; glob = Some glob; why = Some why })
      t.notes
  in
  let consents =
    List.map
      (fun (consent : consent) ->
        let answer =
          match consent.answer with
          | Unanswered -> None
          | Answered { grant; by; at } ->
              let grant = match grant with Once -> "once" | Always -> "always" | Deny -> "deny" | Grant_revoked -> "revoked" in
              Some { Wire.grant; by = Option.map person by; at = iso at; ts = at }
        in
        {
          Wire.consent = consent.id; agent = consent.agent; what = consent.what;
          reach = Option.map (function Protocol.Call_reads -> "reads" | Call_changes -> "changes") consent.reach;
          steered_by = (match consent.steering with Plain -> None | Steered sources -> Some sources); answer;
        })
      t.consents
  in
  let independence =
    Derived.Foreign.of_json
      (match t.independence with
      | Independent proof -> Wire.independent_to_json { independent = Derived.Foreign.taken (Independent.to_json proof) }
      | Absent absence ->
          let absent, insiders =
            match absence with
            | Asker_unknown -> ("asker-unknown", [])
            | Written_by_a_person -> ("written-by-a-person", [])
            | Written_by_a_widget -> ("written-by-a-widget", [])
            | No_approval -> ("no-approval", [])
            | Only_insiders insiders -> ("only-insiders", List.map person insiders)
          in
          Wire.absent_to_json { absent; insiders })
  in
  let outcome =
    Derived.Foreign.of_json
      (match t.outcome with
      | Waiting -> Wire.standing_to_json { state = "waiting"; note = None }
      | Accepted -> Wire.standing_to_json { state = "accepted"; note = None }
      | Returned note -> Wire.standing_to_json { state = "returned"; note = Some note }
      | Merged { commit; at; rollback } ->
          let rollback =
            match rollback with
            | Available command -> { Wire.command; used = None }
            | Used { command; change; commit; at } -> { Wire.command; used = Some { change; commit; at = iso at; ts = at } }
          in
          Wire.merged_to_json { state = "merged"; commit; at = iso at; ts = at; rollback })
  in
  (Wire.record_to_json
     {
       change = t.change; claim = t.claim; staged = { at = iso t.staged; ts = t.staged }; origin; files; checks; notes = (match notes with [] -> None | _ -> Some notes); consents;
       operators = List.map person t.operators; rulings = List.map (fun ruling -> Derived.Foreign.taken (Ruling.to_json ruling)) t.rulings;
       independence; outcome;
     }
   :> Yojson.Safe.t)
