open QCheck2

(** Where words are typed: the start prompt, or a chat's composer. *)
type composer =
  | Start_prompt
  | Chat of { routed : Protocol.goal_target option; standing : [ `Ended | `Running ]; to_agent : [ `Chat | `Its_agent ]; mixed : Agents.mixed }

let () =
  let session = Protocol.Session_id "s" in
  let shown = function
    | Start_prompt -> "the start prompt"
    | Chat { routed; standing; to_agent; mixed } ->
        String.concat " "
          [
            "a chat routed";
            Option.fold ~none:"by nobody yet"
              ~some:(function
                | Protocol.Workspace { surface = Widget; _ } -> "to a widget"
                | Workspace { surface = Layer; _ } -> "to a layer"
                | Workspace { surface = Arrangement; _ } -> "to an arrangement"
                | Project -> "to the project")
              routed;
            (match standing with `Ended -> "that ended" | `Running -> "that runs");
            (match to_agent with `Chat -> "to the chat" | `Its_agent -> "to its agent");
            (match mixed with Agents.Offer_new -> "offering a new chat" | Keep_here -> "keeping words here");
          ]
  in
  let widgets = [ "Todomvc"; "SentryIssues" ] in
  let widgets_live () =
    List.mapi (fun at name -> { Protocol.seq = at + 1; ts = 0.; session; body = Widget_live { widget = Widget_id name; shape = Card_shape; parts = [] } }) widgets
  in
  let summons =
    let open Gen in
    let panels =
      List.filter_map
        (fun (entry : Self.Catalogue.entry) -> match (entry.ref.kind, entry.where.place) with (View | Widget), Panel { view; _ } -> Some (view, entry.names) | _ -> None)
        (Self.Catalogue.entries (Self.Catalogue.of_live (widgets_live ()) Self.Catalogue.unseen))
    in
    let named = oneof_list panels >>= fun (view, names) -> map (fun name -> (view, name)) (oneof_list names) in
    map
      (fun ((verb, article, tail, cased), (view, name)) -> (view, cased (String.concat " " (List.filter (fun word -> word <> "") [ verb; article; name; tail ]))))
      (pair
         (quad
            (oneof_list [ "show"; "open"; "display"; "activate"; "bring up"; "покажи"; "открой" ])
            (oneof_list [ ""; "the"; "my" ])
            (oneof_list [ ""; "panel"; "please"; "view" ])
            (oneof_list [ Fun.id; String.capitalize_ascii; String.uppercase_ascii ]))
         named)
  in
  let composers =
    let open Gen in
    oneof
      [
        pure Start_prompt;
        map
          (fun (routed, standing, to_agent, mixed) -> Chat { routed; standing; to_agent; mixed })
          (quad
             (oneof_list
                Protocol.
                  [
                    None;
                    Some (Workspace { place = Personal; surface = Widget });
                    Some (Workspace { place = Shared; surface = Widget });
                    Some (Workspace { place = Personal; surface = Layer });
                    Some Project;
                  ])
             (oneof_list [ `Ended; `Running ])
             (oneof_list [ `Chat; `Its_agent ])
             (oneof_list Agents.[ Offer_new; Keep_here ]));
        map
          (fun (to_agent, mixed) -> Chat { routed = Some (Workspace { place = Personal; surface = Arrangement }); standing = `Ended; to_agent; mixed })
          (pair (oneof_list [ `Chat; `Its_agent ]) (oneof_list Agents.[ Offer_new; Keep_here ]));
      ]
  in
  Pbt.run
    [
      Test.make ~name:"a summon word reaches its summon from every composer: the start prompt, and a chat of any kind, ended or running, to it or to its agent"
        ~count:(Pbt.count 120)
        ~print:(fun ((_, words), composer) -> words ^ " — in " ^ shown composer)
        (Gen.pair summons composers)
        (fun ((view, words), composer) ->
          let dir = Filename.temp_dir "teaide-pbt-summon" "" in
          Unix.mkdir (Filename.concat dir ".teaide") 0o755;
          Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "replay"}|});
          let log = Result.get_ok (Log.open_ ~dir) in
          let append body = ignore (Log.append log ~session body) in
          let chat = Protocol.Goal_id "g1" and agent = Protocol.Agent_id "a1" in
          List.iter (fun name -> append (Widget_live { widget = Widget_id name; shape = Card_shape; parts = [] })) widgets;
          (match composer with
          | Start_prompt -> ()
          | Chat { routed; standing; _ } ->
              append (Goal_created { goal = chat; text = "an earlier ask" });
              Option.iter (fun target -> append (Goal_routed { goal = chat; target; by = Hints })) routed;
              append (Goal_launched { goal = chat; budget = 1000; branch = ""; model = "replay" });
              append (Agent_spawned { agent; goal = chat; parent = None; task = "an earlier ask"; title = Some "Earlier"; role = None });
              (match standing with `Ended -> append (Goal_ended { goal = chat; ending = Completed { merged = 0 } }) | `Running -> ()));
          let hub = Integration.Hub.start ~project:dir ~path:[] in
          let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
          let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
          let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
          let agents = Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core ~sight:(fun _ -> Lwt.return_none) ~outlines:(fun () -> []) ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ())) ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core)) in
          let before = Log.last log in
          let summoned = Self.Summoning.read (Self.Catalogue.of_live (widgets_live ()) Self.Catalogue.unseen) ~within:None words in
          let arranges goal =
            List.exists
              (fun (event : Protocol.event) ->
                match event.body with
                | Goal_routed { goal = routed; target = Workspace { surface = Arrangement; place = Personal }; by = Hints } -> routed = goal
                | _ -> false)
              (Log.since log before)
          in
          let followed_chat () = List.exists (fun (event : Protocol.event) -> match event.body with Goal_followed { goal; _ } -> goal = chat | _ -> false) (Log.since log before) in
          let reached : ([ `Arranged of Protocol.goal_id | `Followed of Protocol.goal_id | `Other of (Agents.sent, Protocol.problem) result ], Protocol.problem) result =
            match composer with
            | Start_prompt -> Result.map (fun goal -> `Arranged goal) (Agents.start agents ~where:Core_folder ~context:[] ~by:None words)
            | Chat { to_agent; mixed; _ } -> (
                let to_ = match to_agent with `Chat -> Agents.Goal chat | `Its_agent -> Agents.Agent agent in
                match Agents.send agents ~by:"Tester" ~author:None ~context:[] ~to_ ~mixed words with
                | Ok (Started { goal }) -> Ok (`Arranged goal)
                | Ok (Followed { goal; _ }) -> Ok (`Followed goal)
                | Ok (Changed _ | Asked _ | Elsewhere _ | Interjected _ | Questioned _) as other -> Ok (`Other other)
                | Error problem -> Error problem)
          in
          match (Option.bind summoned (function Self.Summoning.Summoned { ops = [ Place_view { view; _ } ]; _ } -> Some view | Summoned _ | Asked _ | Connecting _ | Defining _ | Toolchain _ -> None), composer, reached) with
          | None, _, _ -> Test.fail_report "the words are not read as a summon of one panel"
          | Some placed, _, _ when placed <> view -> Test.fail_reportf "the words summon %s, not %s" placed view
          | Some _, Start_prompt, Ok (`Arranged goal) -> arranges goal || Test.fail_report "the new goal is not routed as an arrangement"
          | Some _, Chat { routed = Some (Workspace { surface = Arrangement; _ }); _ }, Ok (`Followed goal) -> goal = chat && followed_chat ()
          | Some _, Chat { routed = Some (Workspace { surface = Widget | Layer; _ } | Project) | None; _ }, Ok (`Arranged goal) ->
              (goal <> chat || Test.fail_report "the summon went into the chat")
              && (arranges goal || Test.fail_report "the summon's goal is not routed as an arrangement")
              && (not (followed_chat ()) || Test.fail_report "the chat's agent was sent the words")
          | Some _, _, Ok (`Other _) -> Test.fail_report "the words were not a summon here: another chat was offered or a setting changed"
          | Some _, _, Ok (`Arranged _ | `Followed _) -> Test.fail_report "the summon went to the wrong place"
          | Some _, _, Error problem -> Test.fail_reportf "refused: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem)));
    ]
