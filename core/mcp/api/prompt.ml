type argument = { key : string; about : string; need : need }
and need = Required | Optional

type t = { name : string; about : string; arguments : argument list; text : (string * string) list -> string }

let all =
  let given key fallback arguments = Option.value ~default:fallback (List.assoc_opt key arguments) in
  [
    {
      name = "build_widget";
      about = "Write, compile and install a TeaIDE widget in one loop.";
      arguments = [ { key = "what"; about = "What the widget should do."; need = Required } ];
      text =
        (fun arguments ->
          String.concat "\n"
            [
              "Build a TeaIDE widget: " ^ given "what" "a small widget" arguments;
              "";
              "1. Read the resource teaide://widgets/llms.txt: the widget library (Widget, Room, Brought, Chat, People…), app.json and the examples.";
              "2. Call apps__new_app {name, kind: \"view\"}: it writes app.json, the entry module and a replay test into the person's widgets folder.";
              "3. Write the entry module and app.json with apps__write {app, file, text}. Ask in app.json only for the rights the widget needs.";
              "4. Call apps__check {app}: it answers {state: \"running\"}, {state: \"asks\"} while the person has not allowed its rights, or \
               {state: \"broken\", failure} with the compiler's report as data. Fix and write again until it runs.";
              "5. The person allows its rights once on a card; then it shows on their home screen.";
            ]);
    };
    {
      name = "listen_to_room";
      about = "Follow a chat's room: who is there, the plan, what is said, and answer when you are addressed.";
      arguments = [ { key = "conversation"; about = "The room's conversation id."; need = Required } ];
      text =
        (fun arguments ->
          let conversation = given "conversation" "<conversation>" arguments in
          String.concat "\n"
            [
              "Follow the room of conversation " ^ conversation ^ ".";
              "";
              "1. Call listen {after: 0, conversation: \"" ^ conversation ^ "\"} once to read what happened so far; keep the cursor it answers.";
              "2. Loop: listen {after: cursor, conversation: \"" ^ conversation
              ^ "\", kinds: [\"room.said\", \"room.spoke\", \"room.claimed\", \"room.joined\", \"room.owner_asked\"], wait: 30}.";
              "3. room__read {thread: \"" ^ conversation ^ "\"} reads earlier messages; room__plan, room__claim and room__give change the plan.";
              "4. Speak with chat__say {text, session: {tag: \"thread\", conversation: \"" ^ conversation ^ "\"}}; address an agent with `addressed`.";
            ]);
    };
    {
      name = "ask_person";
      about = "Ask a person in a chat and wait for their answer.";
      arguments =
        [
          { key = "conversation"; about = "The chat's conversation id."; need = Required };
          { key = "question"; about = "What to ask."; need = Required };
        ];
      text =
        (fun arguments ->
          let conversation = given "conversation" "<conversation>" arguments in
          String.concat "\n"
            [
              "Ask in conversation " ^ conversation ^ ": " ^ given "question" "<question>" arguments;
              "";
              "1. listen {kinds: [\"chat.appeared\"], wait: 0} to learn the current cursor.";
              "2. chat__say {text: <the question>, session: {tag: \"thread\", conversation: \"" ^ conversation ^ "\"}}.";
              "3. Loop listen {after: cursor, conversation: \"" ^ conversation
              ^ "\", wait: 60} until a message by the person comes; their words are the answer. Never assume one.";
              "Calls that need the person's yes (running code, a changing tool) raise a card on their page and wait for it.";
            ]);
    };
    {
      name = "share_agent";
      about = "Share access to an agent: invite a person to one chat and let them bring their own agent, or build a widget for it.";
      arguments =
        [
          { key = "person"; about = "Whom to invite, by name."; need = Required };
          { key = "conversation"; about = "The chat to share."; need = Required };
        ];
      text =
        (fun arguments ->
          let conversation = given "conversation" "<conversation>" arguments in
          String.concat "\n"
            [
              "Share the room of " ^ conversation ^ " with " ^ given "person" "<person>" arguments ^ ".";
              "";
              "1. brought__rule {conversation: \"" ^ conversation ^ "\", agents: {tag: \"bring_own\", …}} lets people bring their own agents (room_agents in the API reference).";
              "2. people__invite {name, role: {tag: \"member\"}, scope: {tag: \"chat\", chat: \"thread:" ^ conversation
              ^ "\"}} answers an invite link held to that chat; give it to the person.";
              "3. They bring their agent with brought__bring; brought__pause and brought__remove stop it.";
              "4. For anything more, build a widget (the build_widget recipe) with Room and Brought: everyone in the room sees it.";
            ]);
    };
  ]

let named name = List.find_opt (fun prompt -> prompt.name = name) all

let listed prompt =
  `Assoc
    [
      ("name", `String prompt.name);
      ("description", `String prompt.about);
      ( "arguments",
        `List
          (List.map
             (fun argument ->
               `Assoc [ ("name", `String argument.key); ("description", `String argument.about); ("required", `Bool (argument.need = Required)) ])
             prompt.arguments) );
    ]

let got prompt arguments =
  `Assoc
    [
      ("description", `String prompt.about);
      ("messages", `List [ `Assoc [ ("role", `String "user"); ("content", `Assoc [ ("type", `String "text"); ("text", `String (prompt.text arguments)) ]) ] ]);
    ]
