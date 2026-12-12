open QCheck2

let schema =
  let message kind = { Schema.kind; fields = [] } in
  {
    Schema.ids = [];
    records = [];
    variants = [];
    events = [ message "goal.created" ];
    commands = [ message "chat.say"; message "device.pair" ];
    replies = [ message "invite.minted"; message "problem" ];
  }

let command kind = { Apiparity.message = Command; kind }
let event kind = { Apiparity.message = Event; kind }
let reply kind = { Apiparity.message = Reply; kind }

let shell_pieces =
  [
    ("        Protocol.ChatSay { text = \"hi\" }", [ command "chat.say" ]);
    ("        -- Protocol.DevicePair", []);
    ("        {- Protocol.DevicePair\n   Protocol.ChatSay -} model", []);
    ("        Html.text \"Protocol.GoalCreated\"", []);
    ("        GoalCreated _ -> model", [ event "goal.created" ]);
    ("        DevicePair _ -> model", []);
    ("        Protocol.Problem found -> found", [ reply "problem" ]);
    ("        Other.ChatSay", []);
    ("        P.InviteMinted minted -> minted", [ reply "invite.minted" ]);
    ("        let\n            shown : Protocol.Problem -> Protocol.InviteMinted\n            shown = identity\n        in\n        shown", []);
  ]

let shell_source chosen =
  "module View exposing (view)\n\nimport Protocol exposing (Body(..), Problem)\nimport Protocol as P\n\n\
   type alias Kept =\n    { problem : Protocol.Problem, minted : Protocol.InviteMinted }\n\n\
   view : Protocol.Problem\n    -> Protocol.DevicePair\nview =\n"
  ^ String.concat "\n" (List.map fst chosen)

let widget_pieces =
  [
    ("invite given =\n    Elm.Kernel.Agent.call \"people.invite\" (encode \"chat.say\" given \"invite.minted\")", [ command "chat.say"; reply "invite.minted" ]);
    ("plain =\n    \"device.pair\"", []);
    ("here =\n    Live.listen \"goal.created\" Got", [ event "goal.created" ]);
    ("minted =\n    Live.listen \"invite.minted\" Got", []);
    ("noted =\n    -- Elm.Kernel.Agent.call \"device.pair\"\n    \"device.pair\"", []);
    ("{-| Elm.Kernel.Agent.call \"device.pair\" -}\ndocumented =\n    \"problem\"", []);
  ]

let widget_source chosen = "module People exposing (..)\n\n" ^ String.concat "\n\n" (List.map fst chosen)
let expected chosen = List.sort_uniq compare (List.concat_map snd chosen)
let entries = Gen.(map (List.sort_uniq compare) (list_size (int_range 0 6) (oneof_list [ command "chat.say"; command "device.pair"; event "goal.created"; reply "problem" ])))

let () =
  Pbt.run
    [
      Test.make ~name:"a shell module uses the protocol constructors it names as values, never in a comment, a string, a type or another module"
        ~count:(Pbt.count 300) ~print:shell_source
        Gen.(list_size (int_range 0 12) (oneof_list shell_pieces))
        (fun chosen -> Apiparity.shell schema (shell_source chosen) = expected chosen);
      Test.make ~name:"a widget reaches the kinds its calling definitions write and the events it listens to, never a reply through listen"
        ~count:(Pbt.count 300) ~print:widget_source
        Gen.(map (fun chosen -> List.sort_uniq compare chosen) (list_size (int_range 0 6) (oneof_list widget_pieces)))
        (fun chosen -> Apiparity.widget schema (widget_source chosen) = expected chosen);
      Test.make ~name:"private is what the shell uses and no widget reaches; one more private use is added, one fewer is stale"
        ~count:(Pbt.count 300) (Gen.pair entries entries) (fun (shell, widget) ->
          let current = Apiparity.unreached ~shell ~widget in
          List.for_all (fun entry -> List.mem entry shell && not (List.mem entry widget)) current
          && Apiparity.changes ~baseline:current current = []
          && Apiparity.changes ~baseline:current (List.sort_uniq compare (reply "invite.minted" :: current)) = [ Added (reply "invite.minted") ]
          && List.for_all
               (function Apiparity.Dropped _ -> true | Added _ -> false)
               (Apiparity.changes ~baseline:(List.sort_uniq compare (reply "invite.minted" :: current)) current));
      Test.make ~name:"a baseline written from entries reads back as them, and a line of anything else is refused" ~count:(Pbt.count 200) entries
        (fun chosen ->
          Apiparity.baseline (Apiparity.to_baseline chosen) = Ok chosen
          && Result.is_error (Apiparity.baseline (Apiparity.to_baseline chosen ^ "call chat.say\n")));
    ]
