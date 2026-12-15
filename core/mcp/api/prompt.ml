open Jsonkit.Primitives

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
              "4. Speak with chat__say {text, session: [\"thread\", {conversation: \"" ^ conversation ^ "\"}]}; address an agent with `addressed`.";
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
              "2. chat__say {text: <the question>, session: [\"thread\", {conversation: \"" ^ conversation ^ "\"}]}.";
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
              "1. brought__rule {conversation: \"" ^ conversation ^ "\", agents: [\"bring_own\", {…}]} lets people bring their own agents (room_agents in the API reference).";
              "2. people__invite {name, role: \"member\", scope: [\"chat\", {chat: \"thread:" ^ conversation
              ^ "\"}]} answers an invite link held to that chat; give it to the person.";
              "3. They bring their agent with brought__bring; brought__pause and brought__remove stop it.";
              "4. For anything more, build a widget (the build_widget recipe) with Room and Brought: everyone in the room sees it.";
            ]);
    };
  ]

let named name = List.find_opt (fun prompt -> prompt.name = name) all

(** An argument as [prompts/list] gives it. *)
type listed_argument = { name : string; description : string; required : bool } [@@deriving to_json]

(** A recipe as [prompts/list] gives it. *)
type listing = { name : string; description : string; arguments : listed_argument list } [@@deriving to_json]

(** Who says a recipe's words. *)
type role = User [@name "user"] [@@deriving to_json] [@@compact_variants]

(** What the words are. *)
type kind = Text [@name "text"] [@@deriving to_json] [@@compact_variants]

type words = { type_ : kind; [@key "type"] text : string } [@@deriving to_json]
type message = { role : role; content : words } [@@deriving to_json]

(** A recipe as [prompts/get] gives it. *)
type said = { description : string; messages : message list } [@@deriving to_json]

let listed (prompt : t) =
  listing_to_json
    {
      name = prompt.name;
      description = prompt.about;
      arguments =
        List.map (fun (argument : argument) -> { name = argument.key; description = argument.about; required = (match argument.need with Required -> true | Optional -> false) }) prompt.arguments;
    }

let got (prompt : t) arguments =
  said_to_json { description = prompt.about; messages = [ { role = User; content = { type_ = Text; text = prompt.text arguments } } ] }
