open QCheck2

let questions =
  [
    "какой последний виджет был сделан";
    "какой виджет сделан последним?";
    "что сейчас запущено";
    "сколько токенов ушло";
    "где лежит ShopTables";
    "есть ли у меня виджет с частицами";
    "почему сборка упала";
    "А что бы ты доработал (тока ответ не меняя)?";
    "?";
    "which widget was made last";
    "what is running";
    "what's running now?";
    "where is the particles widget kept";
    "how do I close the left panel";
    "why did the build fail?";
    "is the build green?";
    "does ShopTables read the database?";
    "tell me what changed today";
    "explain what the maker did";
  ]

let work =
  [
    "make it prettier and add a loop";
    "сделай виджет с летающими частицами, которые разлетаются от курсора";
    "сделай виджет который рисует треугольник на канвасе";
    "can you make a widget that draws a triangle?";
    "could you add a dark mode?";
    "можешь сделать виджет с часами?";
    "А можешь сделать виджет с часами?";
    "how about a bigger chart";
    "do the same for the orders table";
    "is it possible to sort by date";
    "add a test for unique_by";
  ]

let about_it = [ "what does it show?"; "что он показывает?"; "why does QueryLab show nothing?"; "почему этот виджет пустой?"; "where is it kept?" ]
let fillers = [ ""; "  "; "ok, "; "hey " ]
let read words = Sessions.Words.read words

let () =
  let session = Protocol.Session_id "s" in
  Pbt.run
    [
      Test.make ~name:"words that ask about TeaIDE or the project read as a question, in English and Russian, with or without a mark" ~count:(Pbt.count 200)
        ~print:(fun (filler, said) -> filler ^ said)
        Gen.(pair (oneof_list [ ""; "  " ]) (oneof_list questions))
        (fun (filler, said) -> match read (filler ^ said) with Question asked -> asked = String.trim (filler ^ said) | Follow _ | Setting _ | Addressed _ -> false);
      Test.make ~name:"work for the agents, a request put as a question among it, never reads as a question" ~count:(Pbt.count 200)
        ~print:(fun (filler, said) -> filler ^ said)
        Gen.(pair (oneof_list fillers) (oneof_list work))
        (fun (filler, said) -> match read (filler ^ said) with Question _ -> false | Follow _ | Setting _ | Addressed _ -> true);
      Test.make ~name:"a short follow-up question in a conversation goes to Ask" ~count:(Pbt.count 30)
        Gen.(pair (oneof_list [ ""; "  " ]) (oneof_list [ "Проверишь?"; "Покажешь?"; "Really?" ]))
        (fun (padding, question) ->
          Sessions.Words.read ~scope:Conversation (padding ^ question ^ padding) = Question question);
      Test.make
        ~name:"a question typed into a widget or project chat that ended goes on in that chat: a turn of the same goal that plans, no new chat, the question kept whole"
        ~count:(Pbt.count 30)
        ~print:(fun (said, routed) -> said ^ " — in a chat routed " ^ match routed with `Widget -> "to a widget" | `Project -> "to the project")
        Gen.(pair (oneof_list (about_it @ questions)) (oneof_list [ `Widget; `Project ]))
        (fun (said, routed) ->
          let dir = Pbt.temp_dir "teaide-pbt-questions" in
          Unix.mkdir (Filename.concat dir ".teaide") 0o755;
          Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "replay"}|});
          let log = Result.get_ok (Log.open_ ~dir) in
          let append body = ignore (Log.append log ~session body) in
          let chat = Protocol.Goal_id "g1" in
          append (Goal_created { goal = chat; text = "A widget that connects to a local SQLite database" });
          append
            (Goal_routed
               { goal = chat; target = (match routed with `Widget -> Workspace { place = Personal; surface = Widget } | `Project -> Project); by = Hints });
          append (Goal_launched { goal = chat; budget = 1000; branch = ""; model = "replay" });
          append (Agent_spawned { agent = Agent_id "a1"; goal = chat; parent = None; task = "the ask"; title = Some "Widget for your TeaIDE"; role = Some Widget_maker });
          (match routed with
          | `Widget -> append (Widget_made { goal = chat; widget = Widget_id "QueryLab"; path = "widgets/QueryLab.elm"; previous = None; source = None; config = None })
          | `Project -> ());
          append (Goal_ended { goal = chat; ending = Completed { merged = 0 } });
          let hub = Integration.Hub.start ~project:dir ~path:[] in
          let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
          let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
          let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
          let agents =
            Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core
              ~sight:(fun _ -> Lwt.return_none)
              ~outlines:(fun () -> [])
              ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ()))
              ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core))
          in
          let before = Log.last log in
          match Agents.send agents ~by:"Tester" ~author:None ~context:[] ~to_:(Goal chat) ~mixed:Offer_new said with
          | Ok (Followed { goal; turn }) ->
              let since = Log.since log before in
              (goal = chat || Test.fail_report "the question went to another goal")
              && (turn = 1 || Test.fail_reportf "the question is turn %d" turn)
              && (List.exists
                    (fun (event : Protocol.event) -> match event.body with Goal_followed { goal; text; _ } -> goal = chat && text = said | _ -> false)
                    since
                 || Test.fail_report "the question is not kept whole as the chat's next turn")
              && (List.for_all
                    (fun (event : Protocol.event) ->
                      match event.body with Goal_created _ | Question_asked _ -> false | _ -> true)
                    since
                 || Test.fail_report "a new goal or chat began")
          | Ok _ -> Test.fail_report "the question did not go on in its chat"
          | Error problem -> Test.fail_reportf "refused: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem)));
    ]
