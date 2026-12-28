open Lwt.Syntax

module Wire = struct
  open Jsonkit.Primitives

  type lane_run = { command : string; agent : string; lane : string } [@@deriving to_json]
end

type offer = { device : string; email : string; offers : Protocol.agent_offer list }

(** Who besides its owner may prompt a brought agent. *)
type others =
  | Owner_only of Backing.plan  (** It runs on her plan, which answers only her. *)
  | On_her_key of { requests : Brought.Terms.requests; mutable always : string list  (** People she lets in without asking again. *) }

type brought = {
  conversation : Protocol.conversation_id;
  runtime : Protocol.brought_runtime;
  key : string;
  rights : Brought.Rights.t;
  others : others;
  name : string;  (** As the room says it: Asya’s Codex. *)
  mutable running : [ `Asks | `Lets ];  (** Whether she answered "always" to running code. *)
}

(** Whether her device can still answer: a link that ended stays ended, and she comes back over a new one. *)
type standing = Linked | Gone

type guest = {
  invite : Team.Invite.t;
  owner : Protocol.steerer;
  link : Link.t;
  mutable standing : standing;
  mutable offer : offer option;
  mutable agent : brought option;
  mutable next : int;
  turns : (int, (string, string) result Lwt.u) Hashtbl.t;
  asks : (int, Brought.Wire.answer Lwt.u * brought) Hashtbl.t;  (** What her agent asks her, open until she answers on her page or her terminal. *)
  calls : Works.t;  (** What the turn under way asked TeaIDE's MCP server and waits for. *)
  mutable bringing : Brought.Wire.up Lwt.u option;
  brings : Lwt_mutex.t;  (** One runtime at a time is asked of her device. *)
}

type t = {
  log : Log.t;
  session : Protocol.session_id;
  rooms : Rooms.t;
  agents : Agents.t;
  door : Team.Door.t;
  veil : Team.Veil.t;  (** Everything sent down to her device is drawn as a guest gets it. *)
  chat : Protocol.conversation_id -> unit -> (Rooms.chat, Protocol.problem) result Lwt.t;
  guests : (string, guest) Hashtbl.t;
  mutable ledger : Brought.Ledger.t;
}

let create log ~session ~rooms ~agents ~door ~veil ~chat = { log; session; rooms; agents; door; veil; chat; guests = Hashtbl.create 4; ledger = Brought.Ledger.empty }
let keyed (Protocol.Conversation_id key) = key
let append t body = ignore (Log.append t.log ~session:t.session body)
let closed guest = Lwt.catch (fun () -> Link.close guest.link) (fun (_ : exn) -> Lwt.return_unit)

let sent t guest down =
  match guest.standing with
  | Gone -> Lwt.return_unit
  | Linked ->
      Lwt.catch
        (fun () -> Link.send guest.link (Yojson.Safe.to_string (Team.Veil.drawn t.veil Guest (Brought.Wire.down_to_json down :> Yojson.Safe.t))))
        (function Lwt.Canceled -> Lwt.fail Lwt.Canceled | (_ : exn) -> closed guest)
let room_owner t = Team.Handle.to_string (Team.Door.owner t.door).profile.handle

let rules t conversation =
  List.fold_left
    (fun rules (event : Protocol.event) ->
      match event.body with Room_agents_set { conversation = set; agents; by = _ } when set = conversation -> Brought.Rules.of_protocol agents | _ -> rules)
    Brought.Rules.Room_agent_only (Log.since t.log 0)

let settled t guest ~ask ~(by : Protocol.steerer) (answer : Brought.Wire.answer) =
  Option.iter
    (fun (waiting, (agent : brought)) ->
      Hashtbl.remove guest.asks ask;
      append t
        (Room_owner_answered
           { conversation = agent.conversation; agent = agent.key; ask; answer = (match answer with Yes -> Owner_yes | No -> Owner_no | Always -> Owner_always); by });
      Lwt.async (fun () -> sent t guest (Ask_over { ask }));
      Lwt.wakeup_later waiting answer)
    (Hashtbl.find_opt guest.asks ask)

let unasked t guest =
  Lwt.async (fun () -> Works.ended guest.calls);
  List.iter (fun ask -> settled t guest ~ask ~by:guest.owner Brought.Wire.No) (List.of_seq (Hashtbl.to_seq_keys guest.asks))

let replied t guest turn outcome =
  Option.iter
    (fun waiting ->
      Hashtbl.remove guest.turns turn;
      unasked t guest;
      Lwt.wakeup_later waiting outcome)
    (Hashtbl.find_opt guest.turns turn)

let dropped t guest why =
  List.iter
    (fun turn ->
      Lwt.async (fun () -> sent t guest (Turn_over { turn }));
      replied t guest turn (Error why))
    (List.of_seq (Hashtbl.to_seq_keys guest.turns));
  unasked t guest

let taken_back = "This agent left the room before it answered."

let away = "the guest's device went away"

let reach t guest (agent : brought) =
  let asked (about : Brought.Wire.about) =
    match guest.standing with
    | Gone -> Lwt.return Brought.Wire.No
    | Linked ->
    let answer, answered = Lwt.wait () in
    guest.next <- guest.next + 1;
    let ask = guest.next in
    Hashtbl.replace guest.asks ask (answered, agent);
    append t
      (Room_owner_asked
         {
           conversation = agent.conversation;
           agent = agent.key;
           name =
             Option.fold ~none:agent.name
               ~some:(fun (known : Protocol.room_agent) -> known.name)
               (Option.bind (Rooms.found t.rooms agent.conversation) (fun room -> Lanes.Room.agent room agent.key));
           ask;
           owner = guest.owner;
           about = (match about with Running { command } -> About_running { command } | Request { from; text } -> About_request { from; text });
         });
    let* () = sent t guest (Owner_asked { ask; about }) in
    answer
  in
  Rooms.reached t.rooms agent.conversation ~agent:agent.key
    (Some
       (fun (party : Protocol.room_party) ->
         let from = match party with Party_person { by } when by.person <> guest.owner.person -> Some by.name | Party_person _ -> None | Party_agent { agent } -> Some agent in
         let let_in text =
           match (from, agent.others) with
           | None, _ | Some _, On_her_key { requests = Requests_allowed; _ } -> Lwt.return_ok ()
           | Some _, Owner_only plan -> Lwt.return_error (Backing.owner_only plan ~owner:guest.owner.name)
           | Some from, On_her_key { requests = Not_taken; _ } -> Lwt.return_error (Printf.sprintf "%s’s agent takes no requests from others; %s asked." guest.owner.name from)
           | Some from, On_her_key { requests = Ask_me; always } when List.mem from always -> Lwt.return_ok ()
           | Some from, On_her_key ({ requests = Ask_me; _ } as keyed) -> (
               let+ answer = asked (Request { from; text }) in
               match answer with
               | Yes -> Ok ()
               | Always ->
                   keyed.always <- from :: keyed.always;
                   Ok ()
               | No -> Error (Printf.sprintf "%s declined %s’s request." guest.owner.name from))
         in
         {
           Agents.think =
             (fun ~briefing text ->
               let* allowed = let_in text in
               match (allowed, guest.standing) with
               | Error why, _ -> Lwt.return_error why
               | Ok (), Gone -> Lwt.return_error away
               | Ok (), Linked ->
                   let reply, replied = Lwt.wait () in
                   guest.next <- guest.next + 1;
                   let turn = guest.next in
                   Hashtbl.replace guest.turns turn replied;
                   let* () = sent t guest (Turn { turn; text = String.concat "\n\n" [ briefing; "Message: " ^ text ] }) in
                   reply);
           runs =
             (fun command ->
               match (agent.rights.running, agent.running) with
               | Run_in_lane, _ | Ask_agent_owner, `Lets -> Lwt.return Device.Agrees
               | Ask_room_owner, _ ->
                   Consent.ask t.log ~session:t.session For_teaide
                     (Plain
                        (Integration_call
                           { integration = "lane"; tool = "run"; arguments = (Wire.lane_run_to_json { command; agent = agent.name; lane = agent.key } :> Yojson.Safe.t) }))
               | Ask_agent_owner, `Asks -> (
                   let+ answer = asked (Running { command }) in
                   match answer with
                   | Yes -> Device.Agrees
                   | Always ->
                       agent.running <- `Lets;
                       Device.Agrees
                   | No -> Declines));
         }))

let linked t carrier =
  let* opened = Link.answered ~keyed:(fun id -> Option.map snd (Team.Door.keyed t.door ~way:Straight id)) carrier in
  match Result.to_option opened with
  | None -> carrier.close ()
  | Some (id, link) -> (
      match Team.Door.keyed t.door ~way:Straight id with
      | None -> Link.close link
      | Some (invite, _) ->
          let person = Team.Handle.to_string invite.handle in
          let guest =
            {
              invite;
              owner = { person; name = invite.name };
              link;
              standing = Linked;
              offer = None;
              agent = None;
              next = 0;
              turns = Hashtbl.create 2;
              asks = Hashtbl.create 2;
              calls = Works.create ();
              bringing = None;
              brings = Lwt_mutex.create ();
            }
          in
          let ended guest =
            match guest.standing with
            | Gone -> ()
            | Linked ->
                guest.standing <- Gone;
                dropped t guest away;
                Option.iter (fun waiting -> Lwt.wakeup_later waiting (Brought.Wire.Not_brought { why = away })) guest.bringing;
                guest.bringing <- None;
                Option.iter
                  (fun agent ->
                    Rooms.reached t.rooms agent.conversation ~agent:agent.key None;
                    append t (Room_agent_paused { conversation = agent.conversation; agent = agent.key; state = Brought_paused; by = guest.owner }))
                  guest.agent
          in
          Option.iter
            (fun earlier ->
              ended earlier;
              Lwt.async (fun () -> closed earlier))
            (Hashtbl.find_opt t.guests person);
          Hashtbl.replace t.guests person guest;
          let heard (up : Brought.Wire.up) =
          match up with
          | Offer { device; author = _; email; offers } ->
              guest.offer <- Some { device; email; offers };
              Lwt.return_unit
          | Brought _ | Not_brought _ ->
              Option.iter (fun waiting -> Lwt.wakeup_later waiting up) guest.bringing;
              guest.bringing <- None;
              Lwt.return_unit
          | Mcp { call; message } ->
              let answered () =
                let* answer =
                  Option.fold ~none:(Lwt.return_none)
                    ~some:(fun agent -> Option.fold ~none:Lwt.return_none ~some:(Agents.answer t.agents ~chat:(keyed agent.conversation ^ "/" ^ agent.key)) (Json_rpc.read message))
                    guest.agent
                in
                sent t guest (Mcp_answer { call; answer = Option.map (fun answer -> Derived.Foreign.Foreign (Json_rpc.to_json Versioned answer)) answer })
              in
              Works.kept guest.calls ~failed:(fun _ -> closed guest) call (fun _ -> answered ());
              Lwt.return_unit
          | Replied { turn; text } ->
              replied t guest turn (Ok text);
              Lwt.return_unit
          | Turn_failed { turn; why } ->
              replied t guest turn (Error why);
              Lwt.return_unit
          | Owner_answered { ask; answer } ->
              settled t guest ~ask ~by:guest.owner answer;
              Lwt.return_unit
          | Spent { tokens; cost } ->
              Option.fold ~none:Lwt.return_unit
                ~some:(fun agent ->
                  let ledger, standing =
                    Brought.Ledger.charged t.ledger ~payer:guest.owner.person ~day:(int_of_float (Unix.time () /. 86400.)) ~tokens ~cap:agent.rights.cap
                  in
                  t.ledger <- ledger;
                  append t (Room_spent { conversation = agent.conversation; agent = agent.key; payer = guest.owner; tokens; cost });
                  match standing with
                  | Within _ -> Lwt.return_unit
                  | Spent_out ->
                      Rooms.reached t.rooms agent.conversation ~agent:agent.key None;
                      append t (Room_agent_paused { conversation = agent.conversation; agent = agent.key; state = Brought_paused; by = guest.owner });
                      sent t guest (Pause_asked Brought_paused))
                guest.agent
          | Paused state ->
              Option.iter
                (fun agent ->
                  (match state with Brought_working -> reach t guest agent | Brought_paused -> Rooms.reached t.rooms agent.conversation ~agent:agent.key None);
                  append t (Room_agent_paused { conversation = agent.conversation; agent = agent.key; state; by = guest.owner }))
                guest.agent;
              Lwt.return_unit
          | Taken_back ->
              dropped t guest taken_back;
              Option.iter
                (fun agent ->
                  Rooms.reached t.rooms agent.conversation ~agent:agent.key None;
                  append t (Room_agent_left { conversation = agent.conversation; agent = agent.key; by = guest.owner }))
                guest.agent;
              guest.agent <- None;
              Lwt.return_unit
          in
          let rec served () =
            let* frame = Link.receive link in
            match Option.map (Derived.parsed Brought.Wire.up_of_json) frame with
            | Some (Ok up) ->
                let* () = heard up in
                served ()
            | Some (Error (`Derived _)) -> served ()
            | None -> Lwt.return_unit
          in
          Lwt.finalize
            (fun () ->
              let* () = sent t guest (Welcome { owner = room_owner t; room = Team.Door.org t.door }) in
              served ())
            (fun () ->
              ended guest;
              (match Hashtbl.find_opt t.guests person with Some current when current == guest -> Hashtbl.remove t.guests person | Some _ | None -> ());
              closed guest))

let offers t ~(by : Protocol.steerer) conversation =
  let guest = Hashtbl.find_opt t.guests by.person in
  Protocol.Room_offered
    {
      conversation;
      device = Option.bind guest (fun guest -> Option.map (fun offer -> offer.device) guest.offer);
      offers = Option.fold ~none:[] ~some:(fun guest -> Option.fold ~none:[] ~some:(fun offer -> offer.offers) guest.offer) guest;
      rules = Brought.Rules.to_protocol (rules t conversation);
    }

let rule t ~(by : Protocol.steerer) conversation agents =
  match by.person = room_owner t with
  | false -> Error Protocol.Room_owner_only
  | true ->
      append t (Room_agents_set { conversation; agents; by });
      Ok ()

let bring t ~(by : Protocol.steerer) conversation runtime (terms : Protocol.brought_terms) =
  let refused report = Protocol.Room_bring_refused { report } in
  let guest = Hashtbl.find_opt t.guests by.person in
  let planned =
    Option.bind guest (fun guest ->
        Option.bind guest.offer (fun offer ->
            Option.bind
              (List.find_opt (fun (offered : Protocol.agent_offer) -> offered.runtime = runtime) offer.offers)
              (fun (offered : Protocol.agent_offer) ->
                match offered.backing with
                | Backing_claude_plan -> Some Backing.Claude
                | Backing_chatgpt_plan -> Some Chatgpt
                | Backing_program_plan -> Some Program
                | Backing_api_key -> None)))
  in
  let terms = Option.fold ~none:terms ~some:(fun _ -> { terms with requests = Requests_not_taken }) planned in
  match (guest, Brought.Terms.of_protocol terms) with
  | None, _ -> Lwt.return_error (refused "Your TeaIDE is not linked to this room. Run teaide bring with your invite link on your own computer.")
  | Some _, None -> Lwt.return_error (refused "The spend on your account must be a positive number of tokens.")
  | Some guest, Some parsed -> (
      let opens : Brought.Rights.reach = match guest.invite.scope with Project -> Whole_project | Chat _ -> One_chat in
      match Brought.Rights.effective (rules t conversation) { role = guest.invite.role; reach = opens } parsed with
      | Error Room_agent_only -> Lwt.return_error (refused "This room takes only its own agent.")
      | Error (Cannot_drive role) -> Lwt.return_error (refused ("A " ^ Team.Role.to_string role ^ " does not bring agents here."))
      | Ok rights -> (
          Lwt_mutex.with_lock guest.brings @@ fun () ->
          let answer, answered = Lwt.wait () in
          (match guest.standing with Linked -> guest.bringing <- Some answered | Gone -> Lwt.wakeup_later answered (Brought.Wire.Not_brought { why = away }));
          let* () =
            sent t guest
              (Bring_asked
                 {
                   runtime;
                   terms =
                     {
                       terms with
                       skills = (match rights.own_skills with Used_not_shown -> Skills_used_not_shown | Shared_in_room -> Skills_shared | Skills_off -> Skills_off);
                     };
                 })
          in
          let* up = Lwt.pick [ answer; Lwt.map (fun () -> Brought.Wire.Not_brought { why = "her device did not answer in time" }) (Lwt_unix.sleep 60.) ] in
          match up with
          | Brought { runtime; model; terms; shared } -> (
              let name, brand = match runtime with Protocol.Runtime_codex -> ("Codex", "openai") | Runtime_claude_code -> ("Claude Code", "claude") in
              let email = Option.fold ~none:(by.person ^ "@people.teaide.invalid") ~some:(fun offer -> offer.email) guest.offer in
              let device = Option.fold ~none:"" ~some:(fun offer -> offer.device) guest.offer in
              Option.iter
                (fun (earlier : brought) ->
                  dropped t guest "Its owner brought another agent before it answered.";
                  guest.agent <- None;
                  Rooms.reached t.rooms earlier.conversation ~agent:earlier.key None;
                  append t (Room_agent_paused { conversation = earlier.conversation; agent = earlier.key; state = Brought_paused; by = guest.owner }))
                (Option.bind guest.agent (fun (held : brought) -> if held.conversation = conversation && held.runtime = runtime then None else Some held));
              let* joined =
                Rooms.brought t.rooms ~chat:(t.chat conversation) conversation ~owner:guest.owner ~name ~brand ~model
                  { device; email; runtime; terms; skills = shared; state = Brought_working }
              in
              match (joined, guest.standing) with
              | Error problem, _ -> Lwt.return_error problem
              | Ok key, Gone ->
                  append t (Room_agent_paused { conversation; agent = key; state = Brought_paused; by = guest.owner });
                  Lwt.return_error (refused away)
              | Ok key, Linked ->
                  let others = Option.fold ~none:(On_her_key { requests = rights.requests; always = [] }) ~some:(fun plan -> Owner_only plan) planned in
                  let agent = { conversation; runtime; key; rights; others; name = guest.owner.name ^ "’s " ^ name; running = `Asks } in
                  guest.agent <- Some agent;
                  reach t guest agent;
                  let+ () = sent t guest (Granted { agent = key; lane = "teaide/lane/" ^ keyed conversation ^ "/" ^ key }) in
                  Ok ())
          | Not_brought { why } -> Lwt.return_error (refused why)
          | Offer _ | Mcp _ | Replied _ | Turn_failed _ | Spent _ | Paused _ | Taken_back | Owner_answered _ -> Lwt.return_error (refused "her device answered out of turn")))

let owned t ~(by : Protocol.steerer) conversation key =
  let held =
    Hashtbl.fold
      (fun _ guest found -> match guest.agent with Some agent when agent.conversation = conversation && agent.key = key -> Some (guest, agent) | Some _ | None -> found)
      t.guests None
  in
  match held with
  | None -> Error (Protocol.Room_agent_unknown { agent = key })
  | Some (guest, _) when by.person <> guest.owner.person && by.person <> room_owner t -> Error (Protocol.Room_roles_not_yours { agent = key; owner = guest.owner.name })
  | Some found -> Ok found

let pause t ~by conversation ~agent state =
  match owned t ~by conversation agent with
  | Error problem -> Lwt.return_error problem
  | Ok (guest, brought) ->
      (match state with Protocol.Brought_working -> reach t guest brought | Brought_paused -> Rooms.reached t.rooms conversation ~agent None);
      append t (Room_agent_paused { conversation; agent; state; by });
      let+ () = sent t guest (Pause_asked state) in
      Ok ()

let remove t ~by conversation ~agent =
  match owned t ~by conversation agent with
  | Error problem -> Lwt.return_error problem
  | Ok (guest, _) ->
      Rooms.reached t.rooms conversation ~agent None;
      dropped t guest taken_back;
      guest.agent <- None;
      append t (Room_agent_left { conversation; agent; by });
      let+ () = sent t guest Take_back_asked in
      Ok ()

let answered t ~(by : Protocol.steerer) conversation ~agent ~ask (answer : Protocol.owner_answer) =
  match Hashtbl.find_opt t.guests by.person with
  | Some ({ agent = Some brought; _ } as guest) when brought.conversation = conversation && brought.key = agent ->
      settled t guest ~ask ~by (match answer with Owner_yes -> Yes | Owner_no -> No | Owner_always -> Always);
      Ok ()
  | Some _ | None -> Error (Protocol.Room_agent_unknown { agent })
