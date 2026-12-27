(* A chat's review: a link leads to one repository, a comment stands only on a line GitHub's diff shows, and what is sent is
   what stood unsent, once. *)
open QCheck2

(** How a git remote says where a repository is. *)
type address = Https | Https_bare | Ssh | Scp [@@deriving show { with_path = false }]

(** What happens to a review. *)
type step =
  | Opened of int * int  (** A pull request, by its number, at a commit. *)
  | Written of int * int  (** A comment, by its name, with a text. *)
  | Dropped of int
  | Worded
  | Sent
  | Elsewhere of int  (** A comment in another chat. *)
[@@deriving show { with_path = false }]

let () =
  let word = Gen.(map2 (fun first rest -> String.make 1 first ^ rest) (char_range 'a' 'z') (string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9'; oneof_list [ '-'; '_'; '.' ] ]) (int_range 0 8))) in
  let name = Gen.map (fun word -> if String.ends_with ~suffix:".git" word then "x" ^ word ^ "x" else word) word in
  let session = Protocol.Thread_session { conversation = Conversation_id "one" } and other = Protocol.Thread_session { conversation = Conversation_id "two" } in
  let pull number commit : Protocol.pulled =
    { host = "github.com"; repository = "acme/sqlgg"; number; title = "t"; author = "mira"; base = "master"; head = "fix"; url = "u"; checks = Checks_pass; from = "f"; commit = string_of_int commit; folder = "/w" }
  in
  let remark id text : Protocol.review_remark =
    { remark = Remark_id (string_of_int id); by = Remark_by_person; path = "a.ml"; line = New_line { line = id + 1 }; text = string_of_int text; standing = Remark_unsent }
  in
  let step =
    Gen.(
      oneof_weighted
        [
          (2, map2 (fun number commit -> Opened (number, commit)) (int_range 1 2) (int_range 1 2));
          (6, map2 (fun id text -> Written (id, text)) (int_range 0 4) (int_range 0 9));
          (2, map (fun id -> Dropped id) (int_range 0 4));
          (1, pure Worded);
          (2, pure Sent);
          (1, map (fun id -> Elsewhere id) (int_range 0 4));
        ])
  in
  let folded steps =
    let event body = { Protocol.seq = 1; ts = 0.; session = Session_id "s"; body } in
    List.fold_left
      (fun events step ->
        let review = Pull_review.of_events session events in
        let unsent = Option.fold ~none:[] ~some:Pull_review.unsent review in
        let sent id = Option.fold ~none:false ~some:(fun (review : Pull_review.t) -> List.exists (fun (known : Protocol.review_remark) -> known.remark = Remark_id (string_of_int id) && known.standing = Remark_sent) review.remarks) review in
        events
        @
        match step with
        | Opened (number, commit) -> [ event (Pull_review_opened { session; pull = pull number commit }) ]
        | Written (id, _) when sent id -> []
        | Written (id, text) -> [ event (Pull_review_remarked { session; remark = remark id text }) ]
        | Dropped id when sent id -> []
        | Dropped id -> [ event (Pull_review_dropped { session; remark = Remark_id (string_of_int id) }) ]
        | Worded -> [ event (Pull_review_worded { session; answer = Review_changes; words = "w" }) ]
        | Elsewhere id -> [ event (Pull_review_remarked { session = other; remark = remark id 99 }) ]
        | Sent ->
            [ event (Pull_review_sent { session; answer = Review_approve; words = ""; url = "u"; remarks = List.map (fun (remark : Protocol.review_remark) -> remark.remark) unsent }) ])
      [] steps
  in
  let print steps = String.concat "; " (List.map show_step steps) in
  Pbt.run
    [
      Test.make ~name:"a remote's address and a pull request's link lead to the same repository" ~count:(Pbt.count 300) ~print:(fun (address, owner, name, number) -> Printf.sprintf "%s %s/%s#%d" (show_address address) owner name number)
        Gen.(quad (oneof_list [ Https; Https_bare; Ssh; Scp ]) name name (int_range 1 99999))
        (fun (address, owner, name, number) ->
          let remote =
            match address with
            | Https -> Printf.sprintf "https://github.com/%s/%s.git" owner name
            | Https_bare -> Printf.sprintf "https://me@github.com/%s/%s" owner name
            | Ssh -> Printf.sprintf "ssh://git@github.com:22/%s/%s.git" owner name
            | Scp -> Printf.sprintf "git@github.com:%s/%s.git" owner name
          in
          let link = Printf.sprintf "https://github.com/%s/%s/pull/%d/files?w=1#diff" owner (String.uppercase_ascii name) number in
          match (Pull_link.Repository.of_remote remote, Pull_link.of_string link) with
          | Some theirs, Ok (Linked { repository; number = read }) -> read = number && Pull_link.Repository.same theirs repository = `Same
          | _ -> false);
      Test.make ~name:"no text that is not a link or a number is taken for a pull request, and none reaches gh as an option" ~count:(Pbt.count 500) ~print:String.escaped
        Gen.(oneof [ string_small; map (fun (host, owner, number) -> host ^ "/" ^ owner ^ "/x/pull/" ^ number) (triple string_small string_small string_small) ])
        (fun text ->
          match Pull_link.of_string text with
          | Error (`Pull_link said) -> String.equal said text
          | Ok (Numbered number) -> number > 0
          | Ok (Linked { repository; number }) ->
              number > 0 && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '/' -> true | _ -> false) (Pull_link.Repository.full repository)
              && not (String.starts_with ~prefix:"-" (Pull_link.Repository.full repository)));
      Test.make ~name:"a line takes a comment exactly when git's diff shows it on that side" ~count:(Pbt.count 60)
        ~print:Print.(pair (list int) (list int))
        Gen.(pair (list_size (int_range 0 30) (int_range 0 9)) (list_size (int_range 0 30) (int_range 0 9)))
        (fun (before, after) ->
          let folder = Filename.temp_dir "teaide-pbt-places-" "" in
          let write name lines = Out_channel.with_open_bin (Filename.concat folder name) (fun channel -> List.iter (fun line -> Printf.fprintf channel "%d\n" line) lines) in
          write "before" before;
          write "after" after;
          let diff =
            match Lwt_main.run (Git_program.run ~cwd:folder [ "diff"; "--no-index"; "--unified=3"; "--"; "before"; "after" ]) with Ok { out; _ } -> out | Error _ -> Test.fail_report "git did not run"
          in
          let _, _, old_shown, new_shown =
            List.fold_left
              (fun (old_at, new_at, old_shown, new_shown) line ->
                match (line, old_at) with
                | "", _ -> (old_at, new_at, old_shown, new_shown)
                | line, _ when String.starts_with ~prefix:"@@" line -> Scanf.sscanf line "@@ -%d%s@@" (fun first rest ->
                    let plus = String.index line '+' in
                    let new_first = Scanf.sscanf (String.sub line (plus + 1) (String.length line - plus - 1)) "%d" Fun.id in
                    ignore rest;
                    (first, new_first, old_shown, new_shown))
                | _, 0 when old_shown = [] && new_shown = [] && new_at = 0 -> (0, 0, [], [])
                | line, _ -> (
                    match line.[0] with
                    | ' ' -> (old_at + 1, new_at + 1, old_at :: old_shown, new_at :: new_shown)
                    | '-' -> (old_at + 1, new_at, old_at :: old_shown, new_shown)
                    | '+' -> (old_at, new_at + 1, old_shown, new_at :: new_shown)
                    | _ -> (old_at, new_at, old_shown, new_shown)))
              (0, 0, [], []) (String.split_on_char '\n' diff)
          in
          let places = Pull_places.of_diff diff in
          List.for_all
            (fun line ->
              Option.is_some (Pull_places.placed places (Old_line { line })) = List.mem line old_shown
              && Option.is_some (Pull_places.placed places (New_line { line })) = List.mem line new_shown)
            (List.init 34 Fun.id));
      Test.make ~name:"a review holds what was written last and not dropped, and only of the pull request open now" ~count:(Pbt.count 500) ~print Gen.(list_size (int_range 0 25) step) (fun steps ->
          let model =
            List.fold_left
              (fun model step ->
                match (step, model) with
                | Opened (number, _), Some (known, kept) when number = known -> Some (known, kept)
                | Opened (number, _), _ -> Some (number, [])
                | (Written _ | Dropped _ | Worded | Sent | Elsewhere _), None -> None
                | Written (id, text), Some (number, kept) -> (
                    match List.assoc_opt id kept with
                    | Some (_, `Sent) -> model
                    | Some (_, `Unsent) -> Some (number, List.map (fun (known, was) -> (known, if known = id then (text, `Unsent) else was)) kept)
                    | None -> Some (number, kept @ [ (id, (text, `Unsent)) ]))
                | Dropped id, Some (number, kept) -> Some (number, List.filter (fun (known, (_, standing)) -> known <> id || standing = `Sent) kept)
                | Sent, Some (number, kept) -> Some (number, List.map (fun (known, (text, _)) -> (known, (text, `Sent))) kept)
                | (Worded | Elsewhere _), Some _ -> model)
              None steps
          in
          let read =
            Option.map
              (fun (review : Pull_review.t) ->
                ( review.pull.number,
                  List.map
                    (fun (remark : Protocol.review_remark) ->
                      let (Protocol.Remark_id id) = remark.remark in
                      (int_of_string id, (int_of_string remark.text, match remark.standing with Remark_sent -> `Sent | Remark_unsent -> `Unsent)))
                    review.remarks ))
              (Pull_review.of_events session (folded steps))
          in
          read = model);
      Test.make ~name:"what goes to GitHub is every unsent comment and nothing else, and the same answer does not go twice" ~count:(Pbt.count 500)
        ~print:(fun (steps, words) -> print steps ^ " / " ^ words)
        Gen.(pair (list_size (int_range 0 25) step) (oneof_list [ ""; "  "; "Thanks." ]))
        (fun (steps, words) ->
          let events = folded steps in
          Option.fold ~none:true
            ~some:(fun review ->
              List.for_all
                (fun answer ->
                  match Pull_review.Outgoing.of_review review ~answer ~words with
                  | Error `Nothing_said -> String.trim words = "" || Pull_review.unsent review = []
                  | Ok outgoing -> (
                      Pull_review.Outgoing.remarks outgoing = Pull_review.unsent review
                      &&
                      let sent =
                        Protocol.Pull_review_sent
                          { session; answer; words; url = "u"; remarks = List.map (fun (remark : Protocol.review_remark) -> remark.remark) (Pull_review.Outgoing.remarks outgoing) }
                      in
                      match Pull_review.of_events session (events @ [ { Protocol.seq = 2; ts = 1.; session = Session_id "s"; body = sent } ]) with
                      | None -> false
                      | Some after -> Result.is_error (Pull_review.Outgoing.of_review after ~answer ~words)))
                Protocol.[ Review_comment; Review_approve; Review_changes ])
            (Pull_review.of_events session events));
      Test.make ~name:"checks pass only when every one did, and one that failed is told even while others run" ~count:(Pbt.count 300) ~print:Print.(list string)
        Gen.(list_size (int_range 0 6) (oneof_list [ "SUCCESS"; "NEUTRAL"; "SKIPPED"; "FAILURE"; "TIMED_OUT"; "IN_PROGRESS"; "PENDING"; "" ]))
        (fun states ->
          let failed = List.length (List.filter (fun state -> List.mem state [ "FAILURE"; "TIMED_OUT" ]) states) in
          let good = List.for_all (fun state -> List.mem state [ "SUCCESS"; "NEUTRAL"; "SKIPPED" ]) states in
          match Pull_github.checks states with
          | Checks_none -> states = []
          | Checks_pass -> states <> [] && good
          | Checks_running -> failed = 0 && not good
          | Checks_fail { count } -> count = failed && failed > 0);
    ]
