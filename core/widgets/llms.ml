let modules =
  [
    ("Widget", "What an app draws. A view is a `Widget msg`; compose patterns (panel, card, page) before components.", Library.widget);
    ("Live", "A long-lived program: `Live.program { init, update, view, subscriptions }`, the Elm architecture. `Live.attempt` runs a task and gives its result as a message; `Live.listen` follows a source.", Agent.live);
    ("Canvas", "A drawing in a view, through `Widget.drawing`: `Canvas.gl` for WebGL with GLSL shaders as strings, `Canvas.draw` for 2D paths, text and images (data: URLs only). `Time` is the shell's clock, set on every frame; `Canvas.onPointer` gets presses, releases and moves in the canvas's coordinates. A canvas that moves steps its model with `Widget.onFrame msg` (each frame) or `Widget.every ms msg`, the clock a widget has, at most every 33 ms and only while it is on screen.", Agent.canvas);
    ("Bus", "What TeaIDE tells a widget: agents, goals, sessions, people and more. `Bus.on Bus.agents GotAgents` in subscriptions; it needs `\"listen\": \"reads\"` in app.json.", Library.bus);
    ("Scheme", "The protocol of a server for a scheme, and of a filesystem: build one with `Scheme.server { scheme, init, answer }`.", Agent.scheme);
    ("Schemes", "Another app's scheme, read from a widget: `Schemes.list \"recipes\" \"\"` and `Schemes.read \"recipes\" \"tea.md\"`, tasks you run with `Live.attempt`. It needs `\"schemes\": \"reads\"` in app.json.", Library.schemes);
    ("Chat", "The person's chats, for a widget they let in (the Chat API below): `Chat.listen GotActivity` in subscriptions, `Chat.appear Chat.Inline view` as the root of the view. It needs a `chat` section in app.json and the person's Allow.", Library.chat);
    ("Bar", "The app bar, for a widget that waits there and asks for the person when it is time (the Chat API below): `Bar.countdown round Counted` in subscriptions, `Bar.waits` or `Bar.asks` as the root of the view. It needs a `bar` section in app.json and the person's Allow.", Library.bar);
    ("People", "Who is here and invite links, as the person running the widget: `People.here GotPeople` (who is in the project and where), `People.project GotProject` (the project's name, its folder's), `People.zone GotZone` (the owner's clock in minutes east of UTC) and `People.invites GotInvites` in subscriptions, `People.invite { name, role, hours, scope }` and `People.revoke id` as tasks. Roles are Watch, Comment, Drive and RunAndApprove; an invite never has a role above the runner's, only an owner or an approver makes one, and each one asks the person. It needs `\"people\": \"see\"` or `\"people\": \"invite\"` in app.json's rights.", Library.people);
    ("Phone", "Phones and tablets paired with this computer: `Phone.paired GotDevices` in subscriptions, `Phone.reach GotReach` (how a phone reaches this computer now, and the origin it opens), `Phone.pair` (a code, a QR data URI, a link, its lifetime and its reach: SameWifi, Tailscale or NotReachable), `Phone.revoke id` and `Phone.test id` (a test notification) as tasks. Only the computer's owner pairs, and each one asks. It needs `\"devices\": \"see\"` or `\"devices\": \"pair\"` in app.json's rights.", Library.phone);
    ("Cloud", "This computer's TeaIDE account and its devices: `Cloud.account GotAccount` (`Unconfigured` when no cloud server is set, `SignedOut { providers, atWork, ended }` with the providers the server offers, `SigningIn { code, via, until }` while the person finishes in the browser, or `SignedIn { name, device, via }`) and `Cloud.devices GotDevices` (this computer, the account's other devices, and the phones paired here when app.json also grants `\"devices\"`) in subscriptions, `Cloud.signInWith provider` (`GitHub`, `Google`, `Apple`, `Microsoft`) or `Cloud.signInAtWork email` (opens the sign-in page in the browser and answers its code; `Cloud.account` turns `SignedIn` by itself), `Cloud.stopSigningIn`, `Cloud.openSignInAgain`, `Cloud.signIn name` (only on a server started with `--local-sign-in`, else `LocalOff`), `Cloud.signOut` and `Cloud.revoke device` as tasks (revoking a phone paired here unpairs it, which also needs `\"devices\": \"pair\"`). `Cloud.waiting GotWaiting` lists this widget's calls waiting for the person's answer on a consent card (`WaitingToSignIn`, `WaitingToSignOut`, `WaitingToRevoke id`), to say so while one waits. Each person has an account of their own; an unknown work domain is `NoCompanySignIn`. Only the computer's owner signs in. It needs `\"account\": \"see\"` or `\"account\": \"sign-in\"` in app.json's rights.", Library.cloud);
    ("Room", "The rooms of the person's chats, where several agents work at once, each in its own lane: `Room.listen GotRoom` in subscriptions gives each kind of a room's events as a list of `{ seq, kind, payload }` (`room.opened`, `room.claimed`, `room.said`, `room.checkpoint`, …), the events the built-in chat draws its lanes, plan and checkpoints from. It needs `\"room\": \"reads\"` in app.json's rights.modules, a `chat` section with `\"reads\": \"words\"` and the person's Allow.", Library.room);
    ("Brought", "Agents people bring into a room, as the person running the widget: `Brought.offers conversation` (the runtimes this device can bring and the room's rule), `Brought.rule conversation (Brought.BringOwn rules)` (the room's owner only), `Brought.bring conversation Brought.Codex terms`, `Brought.pause conversation agent Brought.Paused`, `Brought.remove conversation agent` and `Brought.answer conversation agent ask Brought.Yes` (what the person's own agent asks them, from `room.owner_asked`) and `Brought.ask conversation agent text` (says text in the chat to that agent, as the person) and `Brought.groom conversation groom Brought.StartTask` (a step of a task two models think through) as tasks; each one asks the person. A brought agent never gets more than the room's rules, the person's role and their terms allow. The room's events come through `Room.listen`. It needs `\"brought\": \"acts\"` in app.json's rights.modules.", Library.brought);
    ("Presence", "Who is here and their typing, as the person running the widget: `Presence.read` (everyone here: id, name, screen, the item they look at and the chat they type in) and `Presence.typing item` or `Presence.stopped` (show the person who pressed typing in a chat, by its key) as tasks. A guest let into one chat sees and types only there. It needs `\"presence\": \"reads\"` or `\"presence\": \"acts\"` in app.json's rights.modules.", Library.presence);
    ("Bars", "Which apps show in the app bar, as the person running the widget: `Bars.place \"eye-break\" Bars.OutOfBar` takes one out on every device, `Bars.InBar` puts it back, `Bars.placed` tells each such step. It needs `\"bars\": \"acts\"` in app.json's rights.modules, and `\"listen\": \"reads\"` to listen.", Library.bars);
    ("Queue", "A chat's queue of waiting messages, as the person running the widget: `Queue.list (Queue.Thread conversation)`, `Queue.raise chat number` (one place up), `Queue.sendNow chat number` and `Queue.remove chat number` as tasks, each answering the queue after; every change asks the person. Anyone in the room who may start work may change it. It needs `\"queue\": \"reads\"` or `\"queue\": \"acts\"` in app.json's rights.modules.", Library.queue);
    ("Running", "The command a chat's agent runs now, as the person running the widget: `Running.look question` as a task (its line, seconds, whether it works, the end of its output, or Nothing) and `Running.skip question key`, which ends that command alone while the agent goes on, and asks the person. It needs `\"running\": \"reads\"` or `\"running\": \"acts\"` in app.json's rights.modules.", Library.running);
    ("Review", "A chat's review of a pull request, as the person running the widget: `Review.history GotSteps` (the pull request opened, comments written, removed and suggested, the review sent), `Review.comment chat { path, line } text`, `Review.edit`, `Review.remove`, and `Review.send chat answer words`, which sends one review to GitHub under the person's name. Every change asks the person first. It needs `\"review\": \"reads\"` or `\"review\": \"acts\"` in app.json's rights.modules.", Library.review);
    ("Spend", "What a room's agents spent: `Spend.read conversation` as a task, one line per paying person and agent with its tokens and cost. It needs `\"spend\": \"reads\"` in app.json's rights.modules.", Library.spend);
    ("Plan", "A room's plan, as the person running the widget: `Plan.read conversation` (tasks, each open or held by an agent under a lease, and the next lease), `Plan.write conversation title`, `Plan.retitle conversation number title` and `Plan.give conversation number agent lease` (a lease from `next` takes it over) as tasks; every change needs the Steer right and asks the person. It needs `\"plan\": \"reads\"` or `\"plan\": \"acts\"` in app.json's rights.modules.", Library.plan);
    ("Browse", "The project's shared browser, one Chrome the people and the agent of a chat watch and drive together, as the person running the widget: `Browse.look after` waits up to 10 s for a frame newer than `after` (a JPEG data URL, who drives, the others' pointers); `Browse.open url`, `Browse.input (Browse.Down x y)`, `Browse.go Browse.Back` drive it and take it from the agent, `Browse.handBack` gives it back; `Browse.hover x y Browse.Picking` shares the pointer and answers the outline under it; `Browse.pick (Browse.AtPoint x y)` answers the element's selector, HTML, styles, crop and source; `Browse.pin (Browse.Thread conversation) words parts Nothing` sends the last pick to a chat as a pin; `Browse.resolve n`, `Browse.logs`, `Browse.forget (Just origin)`; `Browse.listen GotPins` gives `browser.pinned`, `browser.pin_resolved` and `browser.driven`. It needs `\"browse\": \"acts\"` in app.json's rights.modules.", Library.browse);
    ("Audio", "Sound from the person's microphone, kept on this computer: `Audio.recorder GotRecorder` and `Audio.clips GotClips` in subscriptions, `Audio.record` (the system sheet asks, naming the widget, and the person picks a microphone and allows once), `Audio.stop` and `Audio.delete id` as tasks, `Audio.player clip` to play a clip back. Record and play sound only through it, never through Terminal or a command-line tool. It needs `\"audio\": \"acts\"` in app.json's rights.modules.", Library.audio);
    ("Media", "Sounds, pictures and videos from the network: `Media.load url` from a control, then `Media.sound`, `Media.image` or `Media.video` draws it; a sound or a video loaded from a press starts playing for whoever pressed. TeaIDE asks the person about the host first, and one yes covers Fetch too. For an app, list the hosts in app.json's `rights.network`.", Library.media);
    ("Fetch", "The network: `Fetch.get url` reads text, `Fetch.post url body` sends text. In a personal widget, call `Fetch.get` from a control. TeaIDE asks the person about the host before the request goes out. For an app, list the hosts in app.json's `rights.network`; the person's app rights apply.", Device.source Device.Fetch);
    ("Auto", "Build a Carbon widget from data without writing a view.", Library.auto);
  ]

(** One part of the page, short enough for one tool answer. *)
type chapter = { name : string; about : string; text : string }

let fenced language text = "```" ^ language ^ "\n" ^ String.trim text ^ "\n```"

let library =
  let outline source =
    let lines = String.split_on_char '\n' source in
    let top line = line <> "" && line.[0] <> ' ' && not (String.starts_with ~prefix:"--" line) in
    let rec blocks found = function
      | [] -> List.rev found
      | line :: rest when String.starts_with ~prefix:"{-" line ->
          let rec comment taken = function
            | [] -> (List.rev taken, [])
            | line :: rest when String.ends_with ~suffix:"-}" (String.trim line) -> (List.rev (line :: taken), rest)
            | line :: rest -> comment (line :: taken) rest
          in
          let text, rest = if String.ends_with ~suffix:"-}" (String.trim line) && String.length (String.trim line) > 3 then ([ line ], rest) else comment [ line ] rest in
          blocks ((if String.starts_with ~prefix:"{-|" line then `Doc text else `Other) :: found) rest
      | line :: rest when top line ->
          let rec body taken = function
            | next :: rest when not (top next || String.starts_with ~prefix:"{-" next) -> body (next :: taken) rest
            | rest -> (List.rev taken, rest)
          in
          let taken, rest = body [ line ] rest in
          let rec trimmed = function "" :: rest -> trimmed rest | lines -> lines in
          blocks (`Declaration (List.rev (trimmed (List.rev taken))) :: found) rest
      | _ :: rest -> blocks found rest
    in
    let found = blocks [] lines in
    let header = List.find_map (function `Declaration (first :: _ as lines) when String.starts_with ~prefix:"module " first -> Some lines | _ -> None) found in
    let exposed =
      Option.fold ~none:[] ~some:(fun lines ->
          let text = String.concat " " lines in
          match (String.index_opt text '(', String.rindex_opt text ')') with
          | Some opening, Some closing when closing > opening ->
              List.map
                (fun item ->
                  let item = String.trim item in
                  match String.index_opt item '(' with Some at -> (String.sub item 0 at, `Open) | None -> (item, `Closed))
                (String.split_on_char ',' (String.sub text (opening + 1) (closing - opening - 1)))
          | _ -> [])
        header
    in
    let everything = List.mem ("..", `Closed) exposed || List.mem ("", `Open) exposed in
    let named first =
      match String.split_on_char ' ' first with
      | "type" :: "alias" :: name :: _ -> Some (`Alias name)
      | "type" :: name :: _ -> Some (`Type name)
      | name :: ":" :: _ -> Some (`Signature name)
      | _ -> None
    in
    let shown lines =
      match lines with
      | first :: _ -> (
          match named first with
          | Some (`Alias name | `Signature name) when everything || List.mem_assoc name exposed -> Some lines
          | Some (`Type name) when everything || List.assoc_opt name exposed = Some `Open -> Some lines
          | Some (`Type name) when List.assoc_opt name exposed = Some `Closed -> Some [ first ]
          | Some _ | None -> None)
      | [] -> None
    in
    let rec kept doc = function
      | [] -> []
      | `Doc text :: rest -> kept (Some text) rest
      | `Other :: rest -> kept None rest
      | `Declaration lines :: rest -> (
          match shown lines with
          | Some lines -> String.concat "\n" (Option.value ~default:[] doc @ lines) :: kept None rest
          | None -> kept None rest)
    in
    String.concat "\n\n" (String.concat "\n" (Option.value ~default:[] header) :: kept None found)
  in
  List.map (fun (name, about, source) -> { name; about; text = fenced "elm" (outline source) }) modules

let examples =
  let example (example : Examples.t) =
    { name = example.heading; about = "A complete app, examples/apps/" ^ example.folder ^ "."; text =
    String.concat "\n\n"
      [
        "`app.json`:";
        fenced "json" example.app;
        "`" ^ example.module_name ^ ".elm`:";
        fenced "elm" example.source;
        "`tests/replay.json`:";
        fenced "json" example.replay;
      ] }
  in
  List.map example Examples.all

let guide =
  String.concat "\n\n"
    [
       "# TeaIDE apps";
       "> How to write software for TeaIDE: an app is a folder of Elm (Dartea) programs that teagent interprets, with an `app.json` that names it and the rights it asks for. Read this page whole before you write one. Every example below builds and passes its replay test in TeaIDE's CI.";
       "## A widget in a chat";
       "In a chat on the person's Claude Code or Codex login, the session uses TeaIDE's MCP tools to build a widget, inspect its rendered frame and exercise its controls. A running widget stays in the chat with Undo.";
       "If the widget needs a project command that is missing, propose it with `integration__declare`. TeaIDE adds the Commands tool when the person chooses **Add command**. Running it still goes through the command's own consent.";
       "## What an app is";
       String.concat "\n"
         [
           "A folder in the person's widgets folder (`~/.config/teaide/widgets/<name>/`), a project's `widgets/<name>/`, or a pack's folder:";
           "";
           "- `app.json`: the manifest (below).";
           "- One `.elm` file per module. Each module named in `entries` exposes `main : Live.Program model msg (Widget msg)` and runs as a program of its own; the other modules are shared code.";
           "- `tests/replay.json`: a replay test (below).";
           "";
           "Nothing is compiled into TeaIDE: the core type-checks the folder with teagent and runs it in teagent's interpreter. Saving a file reloads the app live. When a save does not load, the last good version keeps running and the app says why.";
           "Start one with `teaide new app <name> --kind view|canvas|server|filesystem|game` (or `--in <folder>`), or say \"new app called <name>\" to TeaIDE.";
         ];
       "## app.json";
       fenced "json"
         (String.concat "\n"
            [
              "{";
              "  \"name\": \"star-field\",                 // lowercase words joined by hyphens, at most 40 characters";
              "  \"title\": \"Star field\",                // what people see";
              "  \"version\": \"0.1.0\",                   // major.minor.patch";
              "  \"author\": \"your-handle\",              // an author TeaIDE does not know gets no network and no project writes until the person allows them";
              "  \"kinds\": [ \"canvas\" ],                // view, canvas, server, filesystem, agent, layer, game: at least one";
              "  \"scheme\": \"stars\",                    // only with server or filesystem: the scheme it answers and its folder /stars";
              "  \"rights\": {                           // every field optional; what is left out is not granted";
              "    \"modules\": { \"listen\": \"reads\" },  // module name to reads or acts: listen (feeds and the Bus), schemes, an integration's module such as jira, api.Github";
              "    \"calls\": [ \"teaide.open_file\" ],    // single calls by full name";
              "    \"files\": \"none\",                    // none, reads or acts";
              "    \"commands\": \"none\",                 // none or run";
              "    \"network\": \"none\",                  // none, or { \"hosts\": [ \"api.example.com\" ] }";
              "    \"people\": \"none\",                   // none, see (who is here) or invite (also make and revoke invite links): the People module";
              "    \"devices\": \"none\",                  // none, see (paired phones) or pair (also pair and unpair): the Phone module";
              "    \"account\": \"none\"                   // none, see (the account and its devices) or sign-in (also sign in, out and remove a device): the Cloud module";
              "  },";
              "  \"chat\": { \"listens\": [ \"chat.active\" ] }, // only for a widget that works with chats: see Chat API";
              "  \"bar\": { \"knows\": [ \"time.active\" ], \"shows\": \"above\" }, // only for a widget in the app bar: see Chat API";
              "  \"entries\": [ \"StarField\" ]           // modules whose main runs";
              "}";
            ]);
       "The comments are for you to read here only: app.json is strict JSON, and a field it does not know is refused.";
       "## The rules";
       String.concat "\n"
         [
           "- There are no plain calls. Everything an app does outside its own model goes through a module the core gives it (an integration's module, `Teaide`, the Bus), and each such module is a right in app.json.";
           "- The ceiling: an app may call only what its imports need and app.json grants, both. An app that imports a module app.json grants nothing of does not load, and the failure names the right to add, such as `\"jira\": \"reads\" (or \"acts\") in rights.modules`.";
           "- `reads` covers the calls that only read; `acts` covers the rest too, and each change still asks the person on a consent card.";
           "- A project's command-line tool is a typed call of the `Commands` module, declared in the project's `.teaide/commands.json` (`Commands.<name>Once (Encode.object [ ... ]) ToMsg`, answering `{ stdout, stderr, exitCode, durationMs, timedOut }`). It runs sealed, in a copy of the project with no network. Use `Terminal.runCommandOnce` only for one plain read no declared command fits, and never build a script of here-documents and temp files.";
           "- On its first run the person sees the rights as one consent card. Until they allow them, an app from an author they do not know only reads: no network, no project writes, no commands. Deny keeps any app to that.";
           "- A widget's program has 32 MiB of text and lists and 5,000,000 interpreter steps per update; a canvas side is at most 16384 pixels.";
           "- Draw only with the `Widget` and `Canvas` modules. The shell draws in Carbon's styles; an app chooses no fonts or colours outside a canvas.";
           "- Keys: `Widget.keys [ ( \"ArrowLeft\", Left ), ... ] body`. On a touch screen a swipe across the body is the arrow key in its direction, so a game bound to the arrows plays on a phone.";
           "- The network: import `Fetch` and list the hosts in `rights.network` (`api.example.com`, or `*.example.com` for every name under it). Nothing else is reachable, a redirect is not followed, and an app from an author the person does not know has no network until they allow it.";
           "- Sounds, pictures and videos from the network: import `Media`, add `\"media\": \"acts\"` to `rights.modules` and the hosts to `rights.network`; `Media.load url` from a control, then `Media.sound`, `Media.image` or `Media.video` draws it.";
           "- Module names `Widget`, `Bus`, `Live`, `Canvas`, `Chat`, `Scheme`, `Schemes`, `Fetch`, `Audio`, `Media`, `Feed`, `Auto`, `Action`, `Desktop`, `Layer` and every integration's are taken.";
         ];
       "## Replay tests";
       String.concat "\n"
         [
           "`tests/replay.json` is `{ \"entry\": \"Module\", \"steps\": [ ... ] }`. The steps run in order in teagent, with no integration and no person; after each step the view is checked as the display channel checks it (a canvas's shaders are compiled). A step is one of:";
           "";
           "- `{ \"shows\": \"text\" }`: some text of the view holds this.";
           "- `{ \"hides\": \"text\" }`: no text of the view holds this.";
           "- `{ \"press\": \"Label\" }`: the button with this label.";
           "- `{ \"key\": \"ArrowRight\" }`: a key bound with `Widget.keys`.";
           "- `{ \"submit\": { \"field\": \"placeholder\", \"text\": \"...\" } }`: the field with this placeholder, given this text.";
           "- `{ \"pointer\": { \"press\": \"down\", \"x\": 80, \"y\": 50 } }`: on the first canvas with `Canvas.onPointer` (down, up or move).";
           "- `{ \"feed\": { \"source\": \"agents\", \"data\": [ ... ] } }`: a source the program listens to answers this.";
           "- `{ \"ticks\": 40 }`: at most this many ticks of the view's clock (`Widget.onFrame`, `Widget.every`), fewer once it stops ticking; a game's loop runs this way.";
         ];
       "## The scheme protocol for servers";
       String.concat "\n"
         [
           "A server answers a scheme (`recipes:`, `game:`, `s3:`). Expose `server : Scheme.Server model Never` from the first module in `entries`, built with `Scheme.server { scheme, init, answer }`, where `answer : Scheme.Request -> model -> ( Scheme.Response, model, Cmd msg )`. A request is `List folder`, `Read path`, `Write path text` or `Remove path`, paths relative to the scheme's root (\"\" is the root); a response is `Listing entries`, `Contents text`, `Done`, `Missing path` or `Refused why`. A filesystem is a server whose paths are files and folders. Answer with `Cmd.none`: an answer with commands is refused for now.";
           "";
           "An app whose `kinds` hold `server` or `filesystem` names its scheme in app.json's `scheme`, the same as the server's. Once the person allows its rights, TeaIDE runs `server` on its own, keeps its model between requests, and mounts it as the folder `/<scheme>` for every agent, through a handle named after the scheme: an agent reads and greps it like a folder of the project (`readIn recipes \"tea.md\"`, `grepIn recipes { pattern = \"tea\", glob = \"**\" }`). A `server` app is mounted read-only. A `filesystem` app is writable: an agent's writes wait in its diff, and your server sees `Write` or `Remove` only after the person approves it. Other widgets read it with the `Schemes` module. Each request has the program's 5,000,000 steps. While the server does not run (the app does not load, or the person has not allowed it yet) the folder is offline, and its card says why.";
           "";
           "The server and the view are two programs: the view does not reach the served model. The examples below call their own `answer` on a copy in their view, which is what a replay test can check.";
         ];
       "## Storage";
       "An app that runs as a server or a filesystem gets its own folder, `<config>/apps/<name>/data/`, bound into its handle as `/data` and into no other app's. A filesystem app's files are kept there, under `data/<scheme>/`, and come back when TeaIDE starts again. Each app has a quota: 64 MiB, or the settings `store.quota` (MiB) and `store.quotas.<name>`; a write past it is refused. Removing the app asks the person whether to keep its data or delete it.";
       "## Publishing to a store";
       String.concat "\n"
         [
           "An app reaches people through a store: a folder (or an https address) of signed packages and a signed `index.json` (docs/store.md). From `teaide new app` to a published package:";
           "";
           "1. `teaide new app <name> --kind <kind>` writes app.json, the entry module, `tests/replay.json` and `store.json` (`summary`, `licence`, `tags`, `screenshots`: PNG paths inside the folder). Fill in `store.json`; the summary is the one line the store lists.";
           "2. `teaide app keygen` makes the author's ed25519 key once (in the macOS Keychain, or a 0600 file elsewhere; it is never printed) and binds its public half to your handle. app.json's `author` must be that handle.";
           "3. `teaide app pack <folder>` writes `<name>-<version>.teaapp`: a deterministic tarball of the folder (hidden files left out) whose content hash is `sha256:<hex>`; the same folder always gives the same bytes.";
           "4. `teaide app sign <package>` seals it with your key: the seal binds the name, the version, app.json's author and the hash.";
           "5. `teaide app publish <package> --store <folder> --title \"<store title>\"` checks the seal, copies the package and its screenshots in, and signs the index again with the store's key. A version must be newer than the store's last one.";
           "";
           "A person installs with `teaide app install <name|file|url>` or the Store screen. Install checks the hash and the seal and shows a consent card with the rights; an update whose rights grow asks again, listing only the new rights. Raise `version` with every change you publish.";
         ];
       "## Chat API";
       String.concat "\n"
         [
           "A person's chats expose what each line is about as a typed subject, and a widget's app.json claims what it does with them. Nothing is granted by default: the claims are lines of the app's consent card, which TeaIDE shows in the chat thread, and the person can take the access away again in Settings, Chats.";
           "";
           "Subjects. A widget receives one as its name, `\"changes\"`, or as its name and fields, `[\"link\", { \"url\": \"...\" }]` (`Feed.constructor` reads the name, `Json.Decode.index 1` the fields):";
           "";
           "- `file.changed`: `checkout`, `path`, `before`, `after` (the file's text), `standing` (`\"undecided\"`, `\"accepted\"` or `\"discarded\"`). An Edited line.";
           "- `file.read`: `checkout`, `path`, `line` (or null). A Read line.";
           "- `changes`: `chat`. The chat's whole set of changes.";
           "- `link`: `url`. A link in the chat's words.";
           "- `command.ran`: `command`, `outcome` (`[\"done\", { \"seconds\": 1.2 }]` or `[\"failed\", { \"code\": 2 }]`). A Ran line.";
           "";
           "The `chat` section of app.json, every field optional:";
         ];
       fenced "json"
         (String.concat "\n"
            [
              "\"chat\": {";
              "  \"opens\":    [ { \"subject\": \"file.changed\", \"as\": \"diff\" } ],              // level 1: Open with ▾ on a line lists this widget; each subject once";
              "  \"previews\": [ { \"subject\": \"link\", \"match\": \"figma.com/file/*\", \"height\": 160 } ], // at most 240 px (drawn from milestone 2)";
              "  \"listens\":  [ \"chat.active\", \"turn.started\", \"turn.finished\" ],      // level 2: that you are in a chat and for how long, turns starting and ending";
              "  \"reads\":    \"words\",                                                // \"none\" (the default) or \"words\": the turns' text too, a separate right; needs listens";
              "  \"appears\":  [ \"inline\", \"banner\", { \"cover\": { \"seconds\": 20 } } ], // where it may show; a cover lasts at most 60 seconds, always with Skip";
              "  \"acts\":     [ \"chat.say\", \"changes.rule\" ]                           // say in the chat it opened from; accept or discard the files it opened (from milestone 2)";
              "}";
            ]);
       String.concat "\n"
         [
           "The Elm side is the `Chat` module (outlined below with the others):";
           "";
           "- `Chat.listen GotActivity` in `subscriptions`: `{ chat : Maybe String, minutes : Int, turn : Maybe Turn }`, the chat the person is in now, their whole minutes in chats, and the newest turn of any chat. A turn's `words` is `Nothing` unless app.json says `\"reads\": \"words\"`: TeaIDE leaves the text out of every event otherwise.";
           "- `Chat.activeFor (Chat.Minutes 20) TimeToRest`: how many periods of 20 minutes the person has spent in chats.";
           "- `Chat.opened Opened`: the subject the person opened with this widget (`Chat.FileChanged { checkout, path, before, after, standing }`, `Chat.FileRead`, `Chat.Changes`, `Chat.Link`, `Chat.CommandRan`), or `Nothing` before they do. Only the subjects app.json `opens` arrive.";
           "- `Chat.appear Chat.Inline view` as the root of the view draws it as a card in the thread, `Chat.Banner` over the composer, `Chat.Cover { seconds = 20, skipped = Skipped }` over the whole screen for at most the seconds app.json grants, with a Skip the person holds for a second, which sends `skipped`. The agents keep working underneath. A view without `Chat.appear` does not show in chats.";
           "";
           "A widget in the app bar (a timer, the weather, a reminder) has a `bar` section in app.json: `\"knows\": [ \"time.active\" ]` lets it count the person's time in TeaIDE, in any app and never which one; `\"shows\": \"above\"` lets it ask for the person above any app, `\"shows\": \"bar\"` keeps it to its place. The `Bar` module:";
           "";
           "- `Bar.countdown { number = 1, seconds = 20 * 60 } Counted` in `subscriptions`: `Bar.Left clock` while the round runs (it stands still while the person is away) and `Bar.Over` at its end. A new `number` starts a new round.";
           "- `Bar.waits { glyph, reading, body, links }` as the root of the view while there is nothing to ask: `reading` is `Widget.Clocks clock` or `Widget.Says \"7°\"` beside the glyph, `body` opens from the item (`Widget.clock clock` for large digits), `links` are its quiet presses.";
           "- `Bar.asks { glyph, reading, heading, text, go, others }` as the root when it is time: a card in the open chat, a banner over any other app. Go back to `Bar.waits` once it is answered.";
           "";
           "In a replay test, feed the countdown: `{ \"feed\": { \"source\": \"bar.countdown:1:1200\", \"data\": { \"state\": \"over\" } } }`.";
           "";
           "Two tools of the `agents` integration help write and test one, for any model and over MCP (`agents__chat_subjects`, `agents__chat_sample`): `agents.chat_subjects` lists the subjects and their fields, and `agents.chat_sample` (`{ \"subject\": \"file.changed\" }`) gives a real one from the person's chats, for a replay step. In a replay test, feed `chat` or `chat.opened` like any source: `{ \"feed\": { \"source\": \"chat.opened\", \"data\": [\"file.changed\", { ... }] } }`. Eye Break and Tiny Editor below are complete examples.";
         ];
     ]

let page =
  String.concat "\n\n"
    ([ guide; "## The modules an app imports" ]
    @ List.concat_map (fun chapter -> [ "### " ^ chapter.name; chapter.about; chapter.text ]) library
    @ [ "## Complete examples" ]
    @ List.concat_map (fun ((example : Examples.t), chapter) -> [ "### " ^ chapter.name ^ " (examples/apps/" ^ example.folder ^ ")"; chapter.text ]) (List.combine Examples.all examples))
  ^ "\n"

let chapters = ({ name = "Guide"; about = "What a widget and an app are, the rules, app.json, replay tests and the Chat API."; text = guide } :: library) @ examples

let resources =
  { Mcp_server.uri = "teaide://widgets/llms.txt"; name = "Writing a TeaIDE app"; about = "The widget library, app.json and the examples: read it before writing a widget."; mime = "text/markdown"; text = page }
  :: List.map
       (fun (name, about, text) -> { Mcp_server.uri = "teaide://widgets/lib/" ^ name ^ ".elm"; name = name ^ ".elm"; about; mime = "text/x-elm"; text })
       modules
