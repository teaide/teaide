open Jsonkit.Primitives

type person = { handle : string; name : string } [@@deriving to_json]
type approval = Not_the_author of person | Approved_by of person
type writer = { agent : string; title : string; model : string option [@option] } [@@deriving to_json]
type standing = Draft | Signed | Returned | Rejected | Landed of string
type comment = { id : Protocol.comment_id; path : string; quote : string; person : string; author : string; said : string; at : float; followed : int option }

type t = {
  change : string;
  goal : string;
  claim : string;
  asker : person option;
  asked : float;
  writer : writer;
  approvals : approval list;
  standing : standing;
  hunks : Protocol.hunk list;
  comments : comment list;
}

let approval ~asker approver =
  Option.fold ~none:(Approved_by approver)
    ~some:(fun (asker : person) -> match String.compare asker.handle approver.handle with 0 -> Approved_by approver | _ -> Not_the_author approver)
    asker

(** A goal as far as the evidence needs it: when it was created, who asked, and the model it runs on now. *)
type goal = { created : float; by : person option; model : string option }

(** A staged change and the approvers whose latest ruling on it is an approval, in the order they first ruled. *)
type staged = { diff : string; author : string; said : string; hunks : Protocol.hunk list; approvers : person list; settled : standing }

type folded = {
  goals : (string * goal) list;
  agents : (string * (string * writer)) list;
  staged : staged list;
  names : (string * string) list;
  notes : comment list;  (** Every comment on a file, its author's name still their id. *)
}

let of_events events =
  let settle (folded : folded) (event : Protocol.event) =
    let goal id change = { folded with goals = List.map (fun (key, known) -> if key = id then (key, change known) else (key, known)) folded.goals } in
    let change key alter = { folded with staged = List.map (fun (s : staged) -> if s.diff = key then alter s else s) folded.staged } in
    match event.body with
    | Goal_created { goal = Goal_id id; _ } -> { folded with goals = folded.goals @ [ (id, { created = event.ts; by = None; model = None }) ] }
    | Goal_asked { goal = Goal_id id; by; name } -> goal id (fun known -> { known with by = Some { handle = by; name } })
    | Goal_launched { goal = Goal_id id; model; _ } -> goal id (fun known -> { known with model = (match model with "" -> known.model | model -> Some model) })
    | Session_set { goal = Goal_id id; setting = Uses_model { model = Some model }; _ } -> goal id (fun known -> { known with model = Some model })
    | Agent_spawned { agent = Agent_id agent; goal = Goal_id id; task; title; _ } ->
        let model = Option.bind (List.assoc_opt id folded.goals) (fun (known : goal) -> known.model) in
        { folded with agents = folded.agents @ [ (agent, (id, { agent; title = Option.value ~default:(Plan.Task.title_of task) title; model })) ] }
    | Diff_staged { diff = Diff_id diff; author = By_agent (Agent_id author); claim; hunks; _ } ->
        { folded with staged = folded.staged @ [ { diff; author; said = claim; hunks; approvers = []; settled = Draft } ] }
    | Review_ruled { item = Item_diff { diff = Diff_id key }; by; name; verdict; _ } ->
        change key (fun s ->
            let others = List.filter (fun (p : person) -> p.handle <> by) s.approvers in
            match verdict with
            | Verdict_approve ->
                { s with approvers = Option.fold ~none:(others @ [ { handle = by; name } ]) ~some:(fun _ -> s.approvers) (List.find_opt (fun (p : person) -> p.handle = by) s.approvers) }
            | Verdict_changes _ -> { s with approvers = others })
    | Review_stood { item = Item_diff { diff = Diff_id key }; standing } ->
        change key (fun s ->
            match (s.settled, standing) with
            | Landed _, _ -> s
            | _, Standing_approved _ -> { s with settled = Signed }
            | _, Standing_changes _ -> { s with settled = Returned }
            | _, Standing_waiting _ -> { s with settled = Draft })
    | Diff_accepted { diff = Diff_id key } -> change key (fun s -> match s.settled with Landed _ -> s | Draft | Signed | Returned | Rejected -> { s with settled = Signed })
    | Diff_returned { diff = Diff_id key; _ } -> change key (fun s -> { s with settled = Returned })
    | Diff_rejected { diff = Diff_id key } -> change key (fun s -> { s with settled = Rejected })
    | Diff_merged { diff = Diff_id key; commit; _ } -> change key (fun s -> { s with settled = Landed commit })
    | Person_invited { person = Person_id id; name; _ } -> { folded with names = (id, name) :: folded.names }
    | Member_signed_in { person; name; _ } -> { folded with names = (person, name) :: folded.names }
    | Comment_added { comment; target = In_file { path; quote; _ }; author = Person_id author; text; _ } ->
        { folded with notes = folded.notes @ [ { id = comment; path; quote; person = author; author; said = text; at = event.ts; followed = None } ] }
    | Goal_followed { comment = Some comment; turn; _ } ->
        { folded with notes = List.map (fun (c : comment) -> match c.id = comment with true -> { c with followed = Some turn } | false -> c) folded.notes }
    | _ -> folded
  in
  let folded = List.fold_left settle { goals = []; agents = []; staged = []; names = []; notes = [] } events in
  List.filter_map
    (fun (s : staged) ->
      Option.bind (List.assoc_opt s.author folded.agents) (fun (goal_id, writer) ->
          Option.map
            (fun (known : goal) ->
              let files = List.sort_uniq String.compare (List.map (fun (hunk : Protocol.hunk) -> hunk.file) s.hunks) in
              {
                change = s.diff;
                goal = goal_id;
                claim = s.said;
                asker = known.by;
                asked = known.created;
                writer;
                approvals = List.map (approval ~asker:known.by) s.approvers;
                standing = s.settled;
                hunks = s.hunks;
                comments =
                  List.map
                    (fun (c : comment) -> { c with author = Option.value ~default:c.author (List.assoc_opt c.author folded.names) })
                    (List.filter (fun (c : comment) -> List.mem c.path files) folded.notes);
              })
            (List.assoc_opt goal_id folded.goals)))
    folded.staged

(** A change's evidence as the source [evidence] writes it. *)
module Written = struct
  type approval = { person : person; independence : string } [@@deriving to_json]

  type comment = { comment : string; path : string; quote : string; person : string; author : string; text : string; at : float; followed : int option [@option] }
  [@@deriving to_json]

  type t = {
    change : string;
    goal : string;
    claim : string;
    asker : person option; [@option]
    asked : float;
    writer : writer;
    approvals : approval list;
    standing : string;
    commit : string option; [@option]
    hunks : Derived.Foreign.t list;
    comments : comment list;
  }
  [@@deriving to_json]
end

let to_json (t : t) =
  (Written.to_json
     {
       change = t.change;
       goal = t.goal;
       claim = t.claim;
       asker = t.asker;
       asked = t.asked;
       writer = t.writer;
       approvals =
         List.map
           (fun approval : Written.approval ->
             match approval with
             | Not_the_author person -> { person; independence = "not-the-author" }
             | Approved_by person -> { person; independence = "unproven" })
           t.approvals;
       standing = (match t.standing with Draft -> "draft" | Signed -> "signed" | Returned -> "returned" | Rejected -> "rejected" | Landed _ -> "landed");
       commit = (match t.standing with Landed commit -> Some commit | Draft | Signed | Returned | Rejected -> None);
       hunks = List.map (fun hunk -> Derived.Foreign.Foreign (Protocol.hunk_to_json hunk)) t.hunks;
       comments =
         List.map
           (fun (c : comment) : Written.comment ->
             let (Protocol.Comment_id id) = c.id in
             { comment = id; path = c.path; quote = c.quote; person = c.person; author = c.author; text = c.said; at = c.at; followed = c.followed })
           t.comments;
     }
    :> Yojson.Safe.t)
