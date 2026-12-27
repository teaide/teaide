open QCheck2

(** Who writes in a chat: the person who runs the core, or a guest of it. *)
type who = Ravi | Sam

(** How a seeded chat ends: kept, deleted by its starter, a tombstone by someone else (which does not count), or hidden here. *)
type ending = Kept | Deleted | Tombstoned_by_other | Hidden

(** A chat as the test seeds it. *)
type chat = {
  starter : who;
  pin : Chat.Event.pin;
  shelf : Chat.Event.shelf;
  visibility : Chat.Event.visibility;
  ending : ending;
  origin : string * string option;
  linked : (string * string option) list;
}

(** A core's chats: the converse that serves them, and the authors as it names them. *)
type world = { converse : Converse.t; log : Log.t; ravi : Chat.Author.t; sam : Chat.Author.t; seeded : (Chat.Ulid.t * chat) list }

let started = [ "."; ".teaide/worktrees/g2" ]
let linked = [ ".teaide/worktrees/g1-a1"; ".teaide/worktrees/g2/.teaide/worktrees/g3" ]
let branches = [ None; Some "main"; Some "teaide/g1-a1" ]

let chats =
  let place worktrees = Gen.pair (Gen.oneof_list worktrees) (Gen.oneof_list branches) in
  Gen.(
    map
      (fun ((starter, pin, shelf, visibility), (ending, origin, linked)) -> { starter; pin; shelf; visibility; ending; origin; linked })
      (pair
         (quad (oneof_list [ Ravi; Sam ]) (oneof_list Chat.Event.[ Pinned; Unpinned ]) (oneof_list Chat.Event.[ Active; Archived ]) (oneof_list Chat.Event.[ Private; Shared ]))
         (triple (oneof_weighted [ (6, pure Kept); (1, pure Deleted); (1, pure Tombstoned_by_other); (1, pure Hidden) ]) (place started) (list_size (int_range 0 2) (place linked)))))
  |> Gen.list_size (Gen.int_range 0 12)

let world chats =
  let made, (ravi, sam, seeded) =
    Fixture.make ~before:(fun ~home ~identity ->
        let author id name = Chat.Author.person ~key:(Chat.Ulid.to_string identity.checkout ^ ":" ^ id) ~name ~colour:"purple" in
        let ravi = author "p1" "Ravi" and sam = author "p2" "Sam" in
        let store = Result.get_ok (Chat.Store.open_ ~home) in
        let written author conversation change =
          Result.get_ok (Chat.Store.record store [ { id = Chat.Ulid.fresh ~time:1_800_000_000_000; conversation; stamp = Chat.Store.stamp store; author; change } ])
        in
        let place (worktree, branch) = Result.get_ok (Chat.Event.place ~worktree ~branch) in
        ( ravi,
          sam,
          List.mapi
            (fun at chat ->
              let id = Chat.Ulid.fresh ~time:1_800_000_000_000 in
              let starter = match chat.starter with Ravi -> ravi | Sam -> sam and other = match chat.starter with Ravi -> sam | Sam -> ravi in
              written starter id (Turn { turn = Said { text = Printf.sprintf "chat %d" at; context = [] }; quoted = None });
              written starter id (Placed { project = identity.project; place = place chat.origin });
              List.iter (fun linked -> written starter id (Linked (place linked))) chat.linked;
              written other id (Pin chat.pin);
              written other id (Shelf chat.shelf);
              written starter id (Visibility chat.visibility);
              (match chat.ending with
              | Kept -> ()
              | Deleted -> written starter id Deleted
              | Tombstoned_by_other -> written other id Deleted
              | Hidden -> written other id Hidden);
              (id, chat))
            chats ))
  in
  { converse = made.converse; log = made.log; ravi; sam; seeded }

let live chat = match chat.ending with Kept | Tombstoned_by_other -> true | Deleted | Hidden -> false

let wanted (listing : Converse.listing) chat =
  live chat
  && match listing with Current -> chat.shelf = Active | Pinned -> chat.pin = Pinned | Archived -> chat.shelf = Archived | Shared -> chat.visibility = Shared | All -> true

(** A thread list as [Converse.listed] answers it: the rows' ids and pins, and the total. *)
type listed = { rows : (string * string) list; total : int; places : (string * string option * int) list }

let listed world selection =
  let json = Converse.listed world.converse selection in
  let open Yojson.Safe.Util in
  {
    rows = List.map (fun row -> (to_string (member "id" row), to_string (member "pin" row))) (to_list (member "threads" json));
    total = to_int (member "total" json);
    places = List.map (fun place -> (to_string (member "worktree" place), to_string_option (member "branch" place), to_int (member "threads" place))) (to_list (member "places" json));
  }

let ids seeded = List.sort compare (List.map (fun (id, _) -> Chat.Ulid.to_string id) seeded)
let print chats =
  let place (worktree, branch) = worktree ^ Option.fold ~none:"" ~some:(fun branch -> " on " ^ branch) branch in
  String.concat "\n"
    (List.map
       (fun chat ->
         Printf.sprintf "%s, %s, %s, %s, %s, started at %s%s"
           (match chat.starter with Ravi -> "Ravi's" | Sam -> "Sam's")
           (match chat.pin with Pinned -> "pinned" | Unpinned -> "unpinned")
           (match chat.shelf with Active -> "active" | Archived -> "archived")
           (match chat.visibility with Private -> "private" | Shared -> "shared")
           (match chat.ending with Kept -> "kept" | Deleted -> "deleted" | Tombstoned_by_other -> "tombstoned by another" | Hidden -> "hidden")
           (place chat.origin)
           (String.concat "" (List.map (fun linked -> ", linked to " ^ place linked) chat.linked)))
       chats)

let listings =
  Test.make ~name:"a thread list shows exactly the live chats its listing asks for, each once, the pinned first in the current list; total counts them all"
    ~count:(Pbt.count 25) ~print chats (fun chats ->
      let world = world chats in
      List.for_all
        (fun (listing : Converse.listing) ->
          let shown = listed world { query = None; listing; worktree = None; branch = None; limit = 1000 } in
          let expected = ids (List.filter (fun (_, chat) -> wanted listing chat) world.seeded) in
          let pins = List.map snd shown.rows in
          (List.sort compare (List.map fst shown.rows) = expected || Test.fail_reportf "listed %s" (Yojson.Basic.to_string (Converse.listing_to_json listing)))
          && shown.total = List.length expected
          && (listing <> Current || pins = List.filter (( = ) "pinned") pins @ List.filter (( = ) "unpinned") pins))
        Converse.[ Current; Pinned; Archived; Shared; All ])

let limited =
  Test.make ~name:"a thread list's limit caps the rows it shows but never the total, and is at least one" ~count:(Pbt.count 15)
    Gen.(pair chats (int_range (-2) 14))
    (fun (chats, limit) ->
      let world = world chats in
      let all = listed world { query = None; listing = All; worktree = None; branch = None; limit = 1000 } in
      let capped = listed world { query = None; listing = All; worktree = None; branch = None; limit } in
      capped.total = all.total && capped.rows = List.filteri (fun at _ -> at < max 1 limit) all.rows)

let placed =
  Test.make ~name:"a thread list for a worktree or a branch holds exactly the live chats started or linked there, and the places count each such chat"
    ~count:(Pbt.count 25) ~print:(fun (chats, _, _) -> print chats)
    Gen.(triple chats (option (oneof_list (started @ linked))) (option (oneof_list (List.filter_map Fun.id branches))))
    (fun (chats, worktree, branch) ->
      let world = world chats in
      let places chat = chat.origin :: chat.linked in
      let there chat =
        List.exists
          (fun (at, on) -> Option.fold ~none:true ~some:(fun wanted -> wanted = at) worktree && Option.fold ~none:true ~some:(fun wanted -> Some wanted = on) branch)
          (places chat)
      in
      let shown = listed world { query = None; listing = All; worktree; branch; limit = 1000 } in
      let live_chats = List.filter (fun (_, chat) -> live chat) world.seeded in
      List.sort compare (List.map fst shown.rows) = ids (List.filter (fun (_, chat) -> there chat) live_chats)
      && List.for_all
           (fun (at, on, count) -> count = List.length (List.filter (fun (_, chat) -> List.mem (at, on) (places chat)) live_chats) || Test.fail_reportf "%s %s counts %d" at (Option.value ~default:"-" on) count)
           shown.places)

let titles =
  let title =
    Gen.oneof
      [
        Pbt.utf8;
        Gen.map (fun n -> String.make n 'a') (Gen.int_range 195 205);
        Gen.map (fun n -> "  " ^ String.make n 'b' ^ " \n") (Gen.int_range 195 205);
        Gen.oneof_list [ ""; "   "; "\n\t"; " Plan the release " ];
      ]
  in
  let shared = lazy (world [ { starter = Ravi; pin = Unpinned; shelf = Active; visibility = Private; ending = Kept; origin = (".", None); linked = [] } ]) in
  Test.make ~name:"renaming a chat keeps its title trimmed; an empty title or one over 200 bytes is refused and the old title stays" ~count:(Pbt.count 100)
    title (fun title ->
      let world = Lazy.force shared in
      let id, _ = List.hd world.seeded in
      let conversation = Protocol.Conversation_id (Chat.Ulid.to_string id) in
      let named () = Result.fold ~ok:(fun json -> Yojson.Safe.Util.(to_string (member "title" json))) ~error:(fun _ -> "") (Converse.shown world.converse conversation) in
      let before = named () in
      let trimmed = String.trim title in
      match (Lwt_main.run (Converse.set world.converse ~role:Owner ~author:world.ravi conversation (Set_title { title })), trimmed) with
      | Error Title_empty, "" -> named () = before
      | Error (Title_too_long { length }), _ -> length = String.length trimmed && length > 200 && named () = before
      | Ok (), _ -> trimmed <> "" && String.length trimmed <= 200 && named () = trimmed
      | Error _, _ -> false)

(** A change a person makes to a chat through its menu. *)
type change = Pin | Unpin | Archive | Restore | Delete of who

let changes =
  Test.make ~name:"pinning, archiving and restoring move a chat between the lists; a deleted chat leaves every list and is gone; the others stay as they were"
    ~count:(Pbt.count 25) ~print:(fun (chats, _) -> print chats)
    Gen.(
      chats >>= fun chats ->
      map (fun steps -> (chats, steps))
        (list_size (int_range 1 8) (pair (int_range 0 11) (oneof_list [ Pin; Unpin; Archive; Restore; Delete Ravi; Delete Sam ]))))
    (fun (chats, steps) ->
      let world = world chats in
      let model =
        List.fold_left
          (fun model (at, change) ->
            match List.nth_opt model at with
            | None -> model
            | Some (id, chat) ->
                let conversation = Protocol.Conversation_id (Chat.Ulid.to_string id) in
                let setting : Protocol.conversation_setting = match change with Pin -> Set_pinned | Unpin -> Set_unpinned | Archive -> Set_archived | Restore -> Set_restored | Delete _ -> Set_deleted in
                let (role : Protocol.role), author = match change with Delete Sam -> (Guest, world.sam) | Delete Ravi | Pin | Unpin | Archive | Restore -> (Owner, world.ravi) in
                let answered = Lwt_main.run (Converse.set world.converse ~role ~author conversation setting) in
                let changed =
                  match (change, answered, live chat) with
                  | _, Error (Conversation_gone _), false -> chat
                  | Pin, Ok (), true -> { chat with pin = Pinned }
                  | Unpin, Ok (), true -> { chat with pin = Unpinned }
                  | Archive, Ok (), true -> { chat with shelf = Archived }
                  | Restore, Ok (), true -> { chat with shelf = Active }
                  | Delete _, Ok (), true -> { chat with ending = Hidden }
                  | _, (Ok () | Error _), _ -> Test.fail_reportf "chat %d answered %s" at (Result.fold ~ok:(fun () -> "ok") ~error:(fun problem -> Protocol.problem_name problem) answered)
                in
                List.mapi (fun index kept -> if index = at then (id, changed) else kept) model)
          world.seeded steps
      in
      List.for_all
        (fun (listing : Converse.listing) ->
          List.sort compare (List.map fst (listed world { query = None; listing; worktree = None; branch = None; limit = 1000 }).rows) = ids (List.filter (fun (_, chat) -> wanted listing chat) model))
        Converse.[ Current; Pinned; Archived; Shared; All ]
      && List.for_all
           (fun (id, chat) ->
             match (Converse.shown world.converse (Conversation_id (Chat.Ulid.to_string id)), live chat) with
             | Ok _, true | Error (Conversation_gone _), false -> true
             | (Ok _ | Error _), _ -> false)
           model)

let unit name check = Test.make ~name ~count:1 (Gen.pure ()) (fun () -> check ())

let units =
  let one = { starter = Ravi; pin = Unpinned; shelf = Active; visibility = Private; ending = Kept; origin = (".", Some "main"); linked = [] } in
  [
    unit "a chat id that is no ULID, or one no chat has, is not found" (fun () ->
        let world = world [ one ] in
        List.for_all
          (fun key -> match Converse.shown world.converse (Conversation_id key) with Error (Conversation_not_found _) -> true | Ok _ | Error _ -> false)
          [ "not-a-ulid"; ""; Chat.Ulid.to_string (Chat.Ulid.fresh ~time:1_800_000_000_000) ]);
    unit "a tombstone counts only when the chat's starter wrote it" (fun () ->
        let world = world [ { one with ending = Tombstoned_by_other }; { one with ending = Deleted } ] in
        List.map fst (listed world { query = None; listing = All; worktree = None; branch = None; limit = 10 }).rows = [ Chat.Ulid.to_string (fst (List.hd world.seeded)) ]);
    unit "a chat its starter deletes is gone, and setting anything on it again says so" (fun () ->
        let world = world [ one ] in
        let conversation = Protocol.Conversation_id (Chat.Ulid.to_string (fst (List.hd world.seeded))) in
        Lwt_main.run (Converse.set world.converse ~role:Owner ~author:world.ravi conversation Set_deleted) = Ok ()
        && List.for_all
             (fun setting -> match Lwt_main.run (Converse.set world.converse ~role:Owner ~author:world.ravi conversation setting) with Error (Conversation_gone _) -> true | Ok () | Error _ -> false)
             [ Protocol.Set_pinned; Set_title { title = "again" }; Set_deleted ]);
    unit "a title of exactly 200 bytes is kept, of 201 refused" (fun () ->
        let world = world [ one ] in
        let conversation = Protocol.Conversation_id (Chat.Ulid.to_string (fst (List.hd world.seeded))) in
        Lwt_main.run (Converse.set world.converse ~role:Owner ~author:world.ravi conversation (Set_title { title = String.make 200 'x' })) = Ok ()
        && Lwt_main.run (Converse.set world.converse ~role:Owner ~author:world.ravi conversation (Set_title { title = String.make 201 'x' })) = Error (Title_too_long { length = 201 }));
    unit "the current list puts a pinned chat first, whatever order the chats came in" (fun () ->
        let world = world [ one; { one with pin = Pinned }; one ] in
        match (listed world { query = None; listing = Current; worktree = None; branch = None; limit = 10 }).rows with
        | (first, "pinned") :: rest -> first = Chat.Ulid.to_string (fst (List.nth world.seeded 1)) && List.for_all (fun (_, pin) -> pin = "unpinned") rest
        | _ -> false);
  ]

(** How a turn of an earlier run ended. *)
type ended = Answered | Failed | Left_open

let cut_off =
  Test.make ~name:"a start closes exactly the turns the last run left open, once, as stopped by its restart, and no chat works any more" ~count:(Pbt.count 25)
    ~print:Print.(list (function Answered -> "answered" | Failed -> "failed" | Left_open -> "left open"))
    Gen.(list_size (int_range 0 6) (oneof_list [ Answered; Failed; Left_open ]))
    (fun turns ->
      let world = world [ { starter = Ravi; pin = Unpinned; shelf = Active; visibility = Private; ending = Kept; origin = (".", Some "main"); linked = [] } ] in
      let conversation = Protocol.Conversation_id (Chat.Ulid.to_string (fst (List.hd world.seeded))) in
      let shown () =
        let open Yojson.Safe.Util in
        Result.fold ~error:(fun _ -> []) ~ok:(fun json -> List.map (fun turn -> (to_string (member "id" turn), to_string (member "kind" turn))) (to_list (member "turns" json))) (Converse.shown world.converse conversation)
      in
      let turn = Option.map fst (List.nth_opt (shown ()) 0) in
      let append body = ignore (Log.append world.log ~session:Fixture.session body) in
      let named at = Protocol.Question_id (Printf.sprintf "old%d" at) in
      List.iteri
        (fun at ended ->
          let question = named at in
          append (Question_asked { question; text = "why?"; items = []; conversation = Some conversation; turn });
          append (Question_step { question; step = 1; description = "reading" });
          match ended with
          | Answered -> append (Question_answered { question; answer = "because"; sources = []; tokens = 1; cost_usd = None })
          | Failed -> append (Question_failed { question; fault = Ask_stopped { cause = Person_stopped } })
          | Left_open -> ())
        turns;
      let closed () =
        List.filter_map
          (fun (event : Protocol.event) -> match event.body with Question_failed { question; fault = Ask_stopped { cause = Core_restarted } } -> Some question | _ -> None)
          (Log.since world.log 0)
      in
      let replies () = List.length (List.filter (fun (_, kind) -> String.equal kind "unanswered") (shown ())) in
      let left = List.filter_map Fun.id (List.mapi (fun at ended -> match ended with Left_open -> Some (named at) | Answered | Failed -> None) turns) in
      let first = Converse.cut_off world.converse in
      let once = (closed (), replies ()) in
      let second = Converse.cut_off world.converse in
      let idle = match Converse.chat_state world.converse (Thread_session { conversation }) with Some (Chat_working _) | None -> false | Some _ -> true in
      (first = Ok () && second = Ok () && fst once = left && snd once = min 1 (List.length left) && (closed (), replies ()) = once && idle)
      || Test.fail_reportf "closed %d of %d, %d replies, idle %b" (List.length (fst once)) (List.length left) (snd once) idle)

let () = Pbt.run (units @ [ cut_off;  listings; limited; placed; titles; changes ])
