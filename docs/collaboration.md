# Collaboration

Several people work in one TeaIDE session: the owner who started the core, and guests the owner invited. Each browser connection is a person with a name, a colour from Carbon's tag palette and an avatar initial.

| Feature | What a person sees |
| --- | --- |
| Presence | Avatars in the header, each with where that person is: screen, open file, queue item. |
| Live cursors | Other people's pointers on the canvas (X6) and their carets and selections in the editor. |
| Co-editing | Each file open in the Code screen (or the portal) is a shared Yjs document; undo only undoes your own typing. |
| Comments | Threads on a text span (anchored to Yjs relative positions), on a widget, on a canvas node. |
| Follow mode | Click an avatar: your screen, the file in their Code screen and their portal follow that person until you stop. |
| Shared decisions | The queue shows who else is looking at or answering the item; the first answer wins. |
| Ask threads | Everyone in the session sees the Ask threads and writes in them: a follow-up from a guest is answered like the owner's, shows under the guest's name and colour, and reaches every open copy of the thread at once. The thread shows who else has it open. |
| Threads through git | A shared thread is a text file in `.teaide/threads/`; commit and push it, and colleagues who pull see it, add to it while you are offline, and push back. Merges never conflict. |

## Sharing anything (design, 2026-12-04)

Built so far: the first sharing verb (below, "The first sharing verb"); the rest is design. TeaIDE can be reprogrammed all the way down, and collaboration has to be just as open. **Nothing is ruled out by the product.** People can share anything and do anything together. Only configuration narrows that, and the configuration is code like the rest of the workspace: the person's layer, the project and the org policy.

### The mechanism: a shared thing is a handle

Sharing reuses the kernel's capabilities, so there is no separate permission system for collaboration:
- To share X with someone with rights R, TeaIDE mints a handle on X with rights R and gives it to that person. The kernel side is R-T163 in the private request log.
- At rest the handle is a macaroon bound to its holder (`network.md` §9.2).
- The giver keeps the revoker. Revoking the grant takes the thing back from everyone it was passed on to.
- A holder can narrow a handle and pass it on, but can never widen it.

Anything the kernel can name can be shared:
- files, folders, or a whole mount of a person's file system, read-only or writable;
- the workspace, a single widget, a layout or a layer;
- a running agent session, with one of three rights: watch, steer, or take the wheel;
- a terminal;
- a model quota or a budget;
- an integration (its secrets stay inside its server);
- a review item;
- a journal, to replay from any point.

### The first sharing verb (built 2026-12-04)

What a person opens by words ("open NOTES.md", "show this") opens only in their own shells: `goal.arranged` journals
whose words they were (`audience`, `speaker`). Saying it is for everyone ("open it for everyone", "show everyone",
"покажи всем") opens it in every shell, a guest's too (`audience`, `everyone`). Words with no person behind them (an
MCP client's) open where they always did: every shell but a guest's. This shares what is open, not a handle on it; the
handle comes with R-T163.

### Ways to work together

- **The live session.** Presence, cursors, co-editing, comments, follow mode, shared threads and phones. All of this is built; see the table above.
- **Agents as participants.** An agent has an avatar and a colour, and its cursor shows in the file it is editing. People can follow an agent the same way they follow a person.
- **A shared wheel.** Everyone watches a running agent think: the agent at the wheel is in the Room's and the Stage's spotlight with its live thinking, folded once the turn is over. Anyone with the steer right can interject in the middle of a turn. Interjections queue under their authors' names, and the wheel can be handed to any member with the steer right, here or not; it then waits in their name, and says so, until they arrive. Built on channels (R-T165): `core/sessions/wheel.ml` folds it from the journal, and words let in reach the running session through its `steer` channel (DESIGN.md §13, The session).
- **The review room.** People go through a diff together and see approvals as they happen. A comment on a line becomes an instruction to the agent (built): journaled as the words of whoever made it one, from the comment; once the goal ended it is a follow-up, and the comment then reads as done with a link to it. The approver's signature produces the evidence card for that change: who asked, which agent wrote it, who approved it, and how to roll it back. Everyone's role there is the roster's.
- **Fork.** Anyone forks an agent's run into a branch of their own, and the two attempts show side by side. This needs a forkable session (R-T13).
- **Rewind.** Anyone who joins late can replay the session from the journal, starting at any point ("while you were away").
- **Voice.** Each session has a voice room where people talk to each other and to the agents (D45).
- **IDE AirDrop.** A person pushes any object straight to another person:
  - what can be pushed: a file into their file system, a widget or layout into their layer, a branch, a session;
  - the receiver sees a card, or an auto-accept rule from their own configuration answers it, and the object lands in their namespace;
  - who can be reached: people in the session, the team roster, the local network (Bonjour/mDNS), and anyone through the relay.
- **A shared budget.** The session shows what each person and each agent in it has spent.
- **Widgets together.** Making a widget is itself a shared session. Everyone sees the Elm program running live, and anyone can edit it.

### Configuration, not limits

The person's layer and the org policy hold these settings:
- who may push to me, and what is auto-accepted from whom (for example, "files from my team land in `~/Drop` without asking");
- what rights a guest gets by default;
- an org ceiling, such as "no writable file-system handles to people outside the org", for companies that want one.

The defaults are generous. The first share between two people asks once. After that the receiver's own rules decide, and a person marked as trusted is never asked.

### Phones

Every way of working together above works on a phone:
- the review room and approvals;
- taking the wheel;
- rewind;
- voice;
- budgets;
- AirDrop from the system share sheet, and receiving drops.

Each surface holds at any width. Phones reach sessions through the relay or a home node, so a phone never has to be reachable itself.

### Transport

The design is in `network.md` §11.5.
- On the local network, devices find each other with no server and connect directly.
- Across the internet, our rendezvous service introduces two devices, which then connect directly by QUIC hole punching. When that fails, our relay carries the traffic but cannot read it.
- A drop for someone who is offline waits in a mailbox on the relay.
- Until all of this exists, people connect with tunnels, as described under "Remote access".
- An invite link is a capability.

### Order

1. **Agents as participants** and **the review room.** They build on today's presence and queue and need no new kernel work.
2. **AirDrop on the local network** for files, widgets and layouts. This comes after `vendor/teagent` moves to handles (R-T163) and once the fs server exists (K5).
3. **The shared wheel**, after R-T165 (built 2026-12-04).
4. **The relay.** This is the largest piece and opens everything to people on other networks.
5. **Fork, rewind and voice.**

## How it works

```
browser ──/ws?token=…──────────────► server ──► kernel, log          (unchanged)
browser ──/collab/feed?token=…─────► Collab.Relay ──► project log    (people, comments)
browser ──/collab/<doc>?token=…────► Collab.Relay ──► .teaide/collab/<sha256(doc)>.ylog
```

The core is a relay and a store, not a CRDT. Yjs updates commute, so the relay appends every update it receives to the document's log and forwards it to everyone else on that document; a newcomer gets the whole log replayed.

### Documents: `/collab/<doc>`

The endpoint speaks the y-websocket wire protocol (`y-protocols` sync and awareness), so the stock `WebsocketProvider` from `y-websocket` connects to it.

- **Names.** `session` carries only presence. `file:<path>@<sha256>` is one file as it was at that version on disk; the browser encodes the name with `encodeURIComponent`.
- **Seeding.** The first time a file document is opened, the core reads the file, checks that it is still at that version and writes one Yjs update that inserts its text into the root `Y.Text` named `text`. If the file moved on, the socket is closed with code 4400 and the editor stays local.
- **Sync step 1.** The client's state vector is ignored; the relay sends every logged update, then an empty sync step 2 (which marks the client synced).
- **Sync step 2 and updates.** Appended to the log (the empty update is dropped) and forwarded to the other peers.
- **The relay's own sync step 1.** On connect the relay sends a state vector so that a client returning with offline edits sends only what is missing. It is computed by reading the struct headers of each logged update (`Collab.Update.runs`), and counts only the gapless prefix of each client's clocks. If an update cannot be read it contributes nothing, and the client simply sends more.
- **Awareness.** Each state is stamped by the relay with the person behind the connection (`person`, plus `user.name`/`user.color` for y-codemirror), so nobody can show up under another name. States go to everyone, the sender included, as y-websocket expects. When a socket closes, its clients are announced gone.
- **Storage.** `.teaide/collab/<sha256 of the name>.ylog`, records of a 4-byte big-endian length and the update bytes, flushed per update. A torn last record is cut on open. Logs are never compacted yet.

### People and comments: `/collab/feed`

The feed uses the same frames as `/ws` (`{"event": …}`, `{"reply": …}`, commands as `{"kind", "payload"}`) but carries only the collaboration part of the log. It exists because `/ws` does not know which person sent a command; the feed's token does.

- Out: a `person.admitted` reply, then every `person.invited`, `comment.added` and `thread.resolved` in the log, live. An `invite.minted` reply answers `person.invite`; a `problem` reply answers anything refused.
- In: `comment.on_file`, `comment.on_widget`, `comment.on_node`, `comment.reply`, `thread.resolve`, `person.invite`, and the Ask thread commands `conversation.ask`, `conversation.reply`, `conversation.fork`, `conversation.set`. Any other command gets `problem wrong_channel`, and these get the same problem on `/ws`.
- Out, for Ask threads: `conversation.started {conversation, turn}` answers the asker, and every published event of a thread is sent to everyone as `conversation.recorded {conversation, event}`.

## Protocol additions

| Kind | What |
| --- | --- |
| id `person`, id `comment` | `p<n>`, and `c<seq>` (the seq of the comment's own event). |
| variant `role` | `owner`, `guest`. |
| variant `target` | `file {path, room, anchor, head, quote}` (anchor and head are base64 `Y.encodeRelativePosition`), `widget {widget}`, `node {node}` with `node` = `<surface>/<cell id>`. |
| event `person.invited` | `{person, name, colour, role}`: logged the first time a person matters (the owner when they first comment or invite). |
| event `comment.added` | `{comment, thread, target, author, text}`; `thread` is `null` for the first comment of a thread. |
| event `thread.resolved` | `{thread, by}`. |
| commands | `comment.on_file {room, anchor, head, quote, text}`, `comment.on_widget {widget, text}`, `comment.on_node {node, text}`, `comment.reply {thread, text}`, `thread.resolve {thread}`, `person.invite {name}`. |
| replies | `person.admitted {person, name, colour, role}`, `invite.minted {person, name, link}`. |
| problems | `wrong_channel`, `comment_empty`, `comment_too_long`, `thread_not_found`, `thread_closed`, `room_invalid`, `target_invalid`, `name_empty`, `name_too_long`, `name_not_text`, `owner_only`. |

Presence and cursors are not in the log: they travel as awareness on the `session` document, as section 10 of the spec asks.

## People and invites

- The owner is whoever holds the launch token the core prints. Their name comes from `TEAIDE_NAME`, else `USER`.
- An approver invites from the header (**Invite**, a name, a role, how long the link lasts, **Create link**). The core enrols the person in the organization's roster with that role and answers with `<origin>/?token=<id>.<secret>`, at an address other computers reach: `TEAIDE_ORIGIN` (Tailscale Serve) when set, else the Wi-Fi address while the owner has Same Wi-Fi on. With neither it makes no link (`invite_unreachable`): never one at `127.0.0.1`, which only the host's own computer opens. The People sheet says where the link opens ("The link opens only on this Wi-Fi.", "…only for people on your tailnet."), and with no address it offers no Create link; signed out of TeaIDE's cloud it offers **Sign in to invite from anywhere**, which opens Home's sign-in (`Action.Account`). Signed in, the link is the app's, `https://app.teaide.dev/#invite=…`, and opens on any network through the cloud, sealed end to end, and the sheet says "The link opens anywhere." (`docs/cloud.md`, "Guests through the cloud"). The modal lists the links that still admit, each with **Revoke**; revoking one closes the sessions it opened. Links survive restarts: `.teaide/team/invites.json` (mode 0600) keeps only each secret's SHA-256. People can also sign in through the organization's identity provider (`docs/decisions.md`, the shared review queue).
- On the Home workspace the owner invites from the Chats app: **Share** opens the People sheet (`packs/home/people`), which invites to this chat by default ("Invite to this chat") or to the whole project ("All of sqlgg"), takes a name, a lifetime and a role, and shows the link once with **Copy**. A guest of one chat sees that chat alone, its changes and the files it touches, under "Greg’s TeaIDE · one chat"; a guest of the project who arrives before the owner has a chat reads "Greg hasn’t opened a chat yet. You’ll land in it when they do." and lands live. A guest never sees a control her role and scope do not allow.
- **A company's links.** While the owner is in a company in TeaIDE's cloud, the sheet asks **Who can open it**: only the company (the default) or anyone with the link; when the company's rule allows no one else, there is no choice. A company's link opens only through the cloud, after a sign-in with a work account (`docs/cloud.md`, "Companies").
- **The secrets check.** Before **Create link** the sheet says in one line what the invite would let its guest reach ("3 secrets in this chat: a GitHub token in “Ran gh auth status”, the file .env and 1 more. Asya sees [redacted]."); **Show** lists each one. The owner's core (`Team.Veil`) looks through the project at most every 30 seconds: files of secrets by name (`.env*`, `*.pem`, `*.key`, `id_ed25519`, `.npmrc`, `credentials`, service-account JSON and the like, tracked or untracked) and token shapes in every text file (`Chat.Redaction.spans`: cloud keys, GitHub and GitLab, Slack, OpenAI and Anthropic, Stripe, npm, private key blocks, bearer tokens and JWTs, `NAME_TOKEN=value`). A chat invite counts the chat's steps and messages, the files it touches and the files of secrets; a project invite counts every file. The patterns are TeaIDE's own.
- **Guest redaction.** One function, `Team.Veil.drawn`, runs at each boundary a guest's bytes cross: the guest's `/ws` events, the collab feed, and the brought relay down to her agent (file reads, diffs, terminal output, search, chat text, tool results). Every token shape and every value the scan found (a `.env`'s values too) reads `[redacted]`; the owner sees everything. A guest cannot open, save, edit or watch a file of secrets, nor a collab document of one (`hidden_from_guests`, "<path> holds secrets, so it stays with Greg."); her agent's `lane.read` of one is refused in plain words, and `cat .env` through `lane.run` comes back redacted. A file created after the last look is still covered by the token shapes, and its values join at the next look.
- Whoever opens a link sees the **Join card** first: who invited them to which project and folder, what their role lets them do, the name they come in under (read-only: the invite fixes it, renaming is not supported yet), and until when the link works. **Join** opens the Chats app at the chat the owner is in (else the list). The guest's bar says "<owner>’s TeaIDE · <project>" instead of Home and the switcher, shows who is here and **Leave** (back to the Join card); the composer says what their role may do. The owner sees the guest's face in the bar and "<name> is viewing" on the chat.
- When the owner revokes the link or it runs out, the guest's `/ws` gets the problem `admission_ended` and closes; the page shows **This invite has ended** and stops reconnecting. A page opened later with the lapsed link gets the same card at once.
- People themselves (id, name, colour) are in the log, so comments keep their authors.
- Colours go round Carbon's tag palette: purple, teal, cyan, magenta, green, blue, red, gray.
- What a person may do is their role's (guest: read and comment; member: also ask the mentor; builder: also start goals, steer agents, call tools; approver: also rule on the queue, answer consent cards, invite). Every effect still runs on the owner's machine: give the builder role only to people you would let run things there.

## Ask threads

A thread is the conversation Ask mode starts: your question, the answer with its sources, and every follow-up. Open the history with the clock icon in the header, the **Threads** action on the Agents page, or "Show the Ask threads" in the palette.

**In a live session.** Guests post follow-ups over the collaboration feed, so each turn carries the name and colour of whoever wrote it; the answer comes from a read-only session on the owner's machine, which is told the earlier turns. Everyone with the thread open sees new turns within a second and sees who else is in it (the tags next to Shared or Private). On a live session guests see the same threads as the owner, private ones included, as they see the rest of the session: private means "not published to git", not "hidden from people you invited".

**Through git, when you are not online together.**

1. Open the thread's overflow menu and choose **Share through git**. TeaIDE writes `.teaide/threads/<thread id>.jsonl` and `.teaide/threads/.gitattributes`. Before writing, it replaces every secret it knows (integration tokens from the Keychain or the environment, OAuth grants, environment variables named like tokens) with `[redacted]`, also when a token is split across lines; if anything that looks like a token remains (a GitHub, Slack, Stripe or AWS key, a JWT, a private key), the thread is not shared and the reason is shown. Edit nothing by hand: remove the turn's secret by keeping the thread private.
2. Commit the file with your change and push. Later turns and renames rewrite the file; commit it again when you push.
3. A colleague who pulls sees the thread in their history within two seconds, with your name on your turns, and can follow up. Their turns land in the same file; when both of you added turns, git merges the two files line by line (`merge=union`), and TeaIDE reads any merge, even one with conflict markers left in, as the union of both sides.
4. **Make private** removes the file from your checkout (commit the removal); copies colleagues already pulled stay theirs. **Delete** deletes the thread everywhere once pushed if you started it; otherwise it only hides it for you.

Every thread remembers where it started: the project (the same on every clone and host), the worktree, relative to the main checkout, and the branch. A goal started from a thread links it to the goal's and each agent's worktree (`teaide/<goal>-<agent>`). The history's worktree dropdown, the Threads widget and `call agents.threads worktree=.teaide/worktrees/g3-a5` (or `branch=…`) show only the threads of one worktree. Renames travel with the file; pins and archives are yours alone. When an agent's change comes from a thread ("Make it a goal" in the thread), its commits carry a `TeaIDE-Thread: <id>` trailer, and `call agents.thread commit=<hash>` names the thread behind a commit.

Moving or renaming the project folder loses nothing: threads live in `.teaide/` inside the project and are found by their ids, not by the folder's path. A core opened in an agent's worktree under `.teaide/worktrees/` uses the main checkout's threads.

## Machines

A machine reached over ssh is an object of the OS, not a side panel (built 2026-12-04). It is named, connected, mounted and shown like anything else, and the person's ssh keeps every secret.

- **An object.** The self map has a `machine` kind (`docs/self.md`): `teaide:machine/<alias>`, and `teaide:machine/local` is this one ("this machine", "этот компьютер"). Its entries are this machine, the machines connected now, and the places the person's ssh knows. Opening one shows its card in the Projects panel: its state (connecting, connected, offline with why, not connected with why), its folder, its mount and what agents may do there, its projects, and Disconnect; "Trust the new key and connect" only when the host key is unknown.
- **Words, with no model.** "подключи меня по ssh", "подключись к work по ssh", "connect to build-box", "connect to deploy@ci.example.org", "open ~/api on the build box" (the folder), "… with write access" (writes through review) start the connection. "open the work machine", "что открыто на work", "what is open on work" open its card. Words that name no machine ask at once.
- **Where to, proposed.** The `machines.known` tool (core, not the model) proposes the places the person's ssh knows: machines connected before (journal), `Host` aliases of `~/.ssh/config` (with HostName and ProxyJump, `Include`s followed at most 16 deep, `Match` blocks skipped, patterns with `*`, `?` or `!` never proposed), plain names of `~/.ssh/known_hosts` (hashed lines and `@` markers skipped), and the project's git remotes over ssh (GitHub, GitLab and Bitbucket skipped: they run no TeaIDE). It returns an alias, a host name and a jump host only. It reads exactly those two files under `~/.ssh`; a value that is not a plain name, user or port (a path, a command, anything with a space) is dropped while reading, so no `IdentityFile`, `CertificateFile`, `IdentityAgent` or key path can reach its answer (`test/pbt/machines`). The question card offers these and "another…"; picking "another…" (by click, touch or keyboard, on the Stage or on a phone's question page) answers it and opens the connect form with its host field focused, so the person types the host there (`decision.asked`'s `elsewhere`).
- **Consent, then a handle.** `machine.connect { host; path?; jump?; accept_new?; access? }` is a tool for agents (`Machine.connect` in a program), for the words above and for the form. Every call goes through the person's consent card naming the host, the folder (the home folder when none is given) and what agents may do: read it, or read it and change it through review. Underneath is `teaide remote` (the person's ssh, agent, config and known_hosts; never a password); the model gets the machine's alias and mount, never a key, a password or a token. `machine.disconnect` and `machines.list` complete it.
- **A mount.** A connected machine's folder is one more entry in `Servers.Mounts`, with no widget: `/<alias>` as typed (`/build-box`; an alias that is not a root name, such as one starting with a digit, is `/machine-<alias>`), with a handle named in lowerCamelCase apart from it (`buildBox`; R-T182) for every goal. Its root is built once at connect and put into every goal's OS as it is (R-T179). Its answer closes over the daemon's ssh link: each request is a `files` request to the remote daemon (`core/node/files.ml`), which answers R-T178's protocol near the files: List, Read with a version (MD5 of the text), Stat, Search (scanned there: at most 20,000 files, 1 MiB each, binary files skipped, 2,000 matches; past a bound it answers `Cut` with why, and the agent's step line says so, R-T181), Write, Remove and Commit (every file written to a temporary one and renamed into place, or everything put back: an accepted diff lands whole or not at all, R-T180). Writes reach it only through `Tools.commit` after the diff is accepted, and only when the person allowed writing. The remote side refuses paths outside the folder and never lists or serves `.git`, `.teaide`, `.ssh`, `.gnupg`, `.aws` or `.netrc`. An older remote daemon without `files` answers `Unsupported`.
- **Offline.** The core asks the daemon every two seconds how each link stands. A link that is down makes the mount offline with why ("the ssh link to work is down; TeaIDE reconnects by itself"): the card says it, the agent's step line says `offline: /work: …`, and a call made then is `Unavailable`, so commit writes nothing. It comes back online by itself when ssh does.
- **Errors in plain words** (`Machines.Failure`), on the card and in the agent's reply, with `teaide remote`'s exit codes: 10, ssh could not reach the host (check the name, network, VPN, sshd); 11, the host key is unknown (check the fingerprint, or trust this new key once with accept-new) or changed (someone may be in the middle; remove it with `ssh-keygen -R` if you know why; never trusted); 12, no TeaIDE build for that OS and processor (build TeaIDE on such a machine and `teaide bundle`, the daemon says the platform); 13, no key in the ssh agent is accepted (add one with `ssh-add`).
- **The form.** "Connect to a machine over SSH" in the palette opens the Projects panel's form: places your ssh knows as buttons, host or alias, folder, jump host, and whether agents may write. Accepting a new host key is offered only after ssh said the key is unknown.

Not done yet: running commands there (a separate Shell object over a handle on that host, later); an app asking for a machine in `app.json`'s rights.

## Remote access

To work on your own other machine, use `teaide remote user@host[:path]` (`docs/dev.md`), or connect it as a machine (above): your ssh carries a loopback port here to that machine's daemon and its projects, so this section's tunnels are for letting other people in.

The core listens on `127.0.0.1` only, on a random port, and nothing here opens another listener but the Wi-Fi switch (below). To let someone on another machine in, carry their traffic to that loopback port through something that authenticates them first. The token is still required on every socket, and the `Origin` check still applies.

### SSH tunnel

The guest forwards the **same** port number, so that the page's origin is still `http://127.0.0.1:<port>`:

```
ssh -N -L <port>:127.0.0.1:<port> owner@owner-host
```

Then they open `http://127.0.0.1:<port>/?token=…` with the token of a link the owner made (the sheet makes links only for an address other computers reach, so the owner reads the token from one). Nothing is exposed beyond the SSH server, which already authenticates them. This also works over a tailnet with Tailscale SSH.

### Tailscale Serve

`tailscale serve` publishes a local port as HTTPS on the tailnet only, behind the tailnet's identity and ACLs:

```
export TEAIDE_ORIGIN=https://owner-host.your-tailnet.ts.net
teaide ~/project                      # prints http://127.0.0.1:<port>/?token=…
tailscale serve --bg http://127.0.0.1:<port>
```

`TEAIDE_ORIGIN` is opt-in. It adds exactly that `https://` origin to the `Origin` check, and invite links are minted with it. Plain `http://` and origins with a path are refused at start. The browser then speaks `wss://` to Tailscale, which forwards to the loopback port.

Never use `tailscale funnel`, an `ngrok`-style public tunnel or a forward bound to `0.0.0.0`: a token in a URL is all that would stand between the internet and a shell. Turn the tunnel off when the session ends (`tailscale serve reset`).

## Phones and tablets

The owner pairs a phone (or a tablet) so it can approve, answer and steer while they are away from the computer. A paired device is a principal of its own that acts for the owner; it never sees the launch token.

### How a phone connects

1. On the computer, **Your devices** (the name at the top of Home) → **Add a device**. The core mints an offer and the sheet shows its QR code, the code (`XXXX-XXXX`, Crockford base32) and the link `<origin>/#pair=XXXX-XXXX`. The origin is `TEAIDE_ORIGIN` when set (Tailscale Serve, HTTPS), else the Wi-Fi address when the person turned **Same Wi-Fi** on, and the sheet says which. With neither, the sheet says the phone can't reach this computer and offers **Allow phones on this Wi-Fi…**.
2. The phone scans the code with its camera (or opens TeaIDE and types it on **This phone isn't paired with TeaIDE**). The page reads the code from the fragment, removes it from the address bar, and asks for a name ("iPhone") on **Pair this phone with TeaIDE**. **Pair** posts `{code, name}` to `/pair` with the page's `Origin`, and the phone lands on Home with the notifications card. A revoked phone says **This phone was disconnected** with its old name and offers **Type a code**.
3. The core answers with the device's credential as a cookie `teaide_device` (`HttpOnly; SameSite=Strict; Max-Age=31536000`, plus `Secure` over HTTPS) and logs `device.paired {device, name, pairing}`. The computer's modal shows **Paired: iPhone**.
4. From then on the phone opens `/` with no token: `GET /device` tells it which device it is (and the VAPID key for push), and `/ws`, `/collab/*` and terminals admit it by the cookie.

```
Tailscale Serve (HTTPS) ──► 127.0.0.1:<port>   phone ── cookie ──► /device, /ws, /collab/feed, /pair, /unpair
Same Wi-Fi on (192.168.1.20:7777) ──► second listener: pairing, paired devices and invite links, plain HTTP
```

### The Wi-Fi switch

**Same Wi-Fi** is the person's switch, not a start flag. It is off until they turn it on in Your devices, after a system sheet in board L's words ("Let phones on this Wi-Fi reach TeaIDE?"), and it stays on until they turn it off (**Change** → **Turn off**). The core opens and closes the LAN listener live (`wifi.set {switch}`, owner only, and a widget needs `"devices": "reach"`; the core says on stderr when it opens or closes). The switch lives in a file, not the log: a widget reads it through `Phone.reach`.

- **One switch per machine.** It is kept in the TeaIDE home (`wifi.json`), so every core of this computer reads the same one. Only one core holds the port: the others wait and try again every 2 s, so when the holder stops, another opens the door. The pairing registry is the machine's too (`devices.json` in the TeaIDE home, written under `devices.lock`), so a phone paired through any core gets into every core, and a revocation cuts the phone's sockets in every core within a second.
- **`TEAIDE_LAN`** only pins the address and port the switch opens (`<private IPv4>[:port]`); without it, the switch opens this machine's private IPv4 address on port 7777. It refuses addresses outside 10/8, 172.16/12, 192.168/16 and 100.64/10, and the core does not start with one.

| Endpoint | What |
| --- | --- |
| `GET /device` | `200 {device, name, push, reach}` for a paired device; `401 {problem}`: `device_unpaired` or `credential_revoked {device}` |
| `POST /pair` | `{code, name}` → `200 {device, name}` and the cookie; `400` `pairing_code_unknown`, `pairing_code_used`, `pairing_code_expired`, `name_*`; `429 pairing_locked`; `500 pairing_unsaved {report}`; `403` without an allowed `Origin` |
| `POST /unpair` | the device revokes itself and the cookie is cleared |
| `device.pair {replaces}` | owner only (the launch token) → `pairing.minted {pairing, code, link, qr, lifetime, reach}` |
| `device.revoke {device}` | the owner, or the device itself → `device.revoked {device, by}`; the device's sockets close |
| `push.subscribe {subscription}`, `push.unsubscribe {endpoint}`, `push.test {device}` | Web Push for a paired device (`docs/decisions.md`, 2026-11-21) |

### Installing TeaIDE

A paired phone installs TeaIDE from Safari: Share (in iOS 26 under ⋯), **Add to Home Screen**, with Open as Web App on. The manifest starts at `/`, which a paired device opens on the new Home; it is standalone, any orientation, `#161616`, with icons at 192, 512 and a maskable 512 and Apple's touch icon. The page is edge to edge (`viewport-fit=cover`, status bar `black-translucent`), and the OS layer (`home.css`) keeps out of the safe areas: D's 54 px band with the agents pill sits under the status bar, the tray, the dots and the sheets stay above the home indicator, and installed, iOS draws the home indicator itself, so the drawn one keeps only its tap target. iOS 26 lays fixed boxes out on a viewport short by the status bar when the page is no taller than it, so installed, the app box is the whole screen (`100lvh`) and holds the fixed layers. In landscape, Home and its system layer keep out of the side insets by the camera, and the pairing form, when an installed app has to pair again, moves below the status bar.

- **The credential.** In the iOS 26 Simulator, Add to Home Screen carries Safari's `teaide_device` cookie into the installed app, which opens paired; both hold the same device credential, so revoking that device on the computer unpairs the installed app too. On an iOS that does not carry it, and after a revocation, the installed app shows the pairing form and needs a new code from the computer.
- **Offline.** `sw.js` keeps the shell's files and `offline.html`, never the page or the core's answers. A start the core does not answer within 4 s shows "Can't reach your Mac. TeaIDE comes back when it can." and reloads by itself once `/device` answers.
- **What needs HTTPS.** A service worker, the offline screen and Web Push need a secure context: `http://127.0.0.1` and `localhost` are one (the Simulator shares the Mac's loopback), the LAN address (`TEAIDE_LAN`, plain HTTP) is not, so a phone on Wi-Fi gets neither offline start nor push until TeaIDE has an HTTPS origin (`TEAIDE_ORIGIN`: Tailscale Serve, later Cloud). In the Simulator, push permission is granted in the installed app but `pushManager.subscribe` is refused (`NotAllowedError`), so push is proven on a device or in `mobile.mjs`.
- **Proof.** `test/e2e/pwa.mjs` (Chrome, iPhone 15 descriptor, the safe areas emulated); the installed layout itself only in the Simulator, since Chrome cannot take `display-mode: standalone`.

### Threat model

| Threat | What stops it |
| --- | --- |
| The launch token leaks through a phone (history, screenshots, sync, a shared link) | The phone never receives it. Its credential is its own, minted so that it is never equal to the launch token and never contains it, and it lives in an `HttpOnly` cookie, never in a URL |
| The pairing code is intercepted (a shoulder, a link preview, server logs) | It is in the URL fragment, which no request carries; it works once, for 5 minutes; Pair needs a tap; a new code can replace it; the computer shows which device paired and can revoke it |
| Guessing codes | 40 bits per code; five wrong codes in a row withdraw every live code (`pairing_locked`) |
| Another site drives the phone's session (CSRF, cross-site WebSocket) | `SameSite=Strict`, and the `Origin` check on `/pair`, `/unpair` and every socket |
| A stolen `.teaide/devices.json` | It holds SHA-256 fingerprints only (mode 0600); the log holds no secret |
| A lost phone | **Revoke** on the computer: the credential stops working at once and its open sockets close; its push subscription is dropped |
| Sniffing on the LAN | Only while the owner has Same Wi-Fi on: plain HTTP lets anyone on that network read the cookie, the code and an invite link. The consent sheet says so before it opens, the sheet keeps saying "not encrypted" while it is on, and Turn off closes the port at once. The listener admits pairing and paired devices and people with an invite link (`Team.Door.By_invite`, never the launch token or an SSO session; no terminals), and refuses non-private addresses. Prefer `TEAIDE_ORIGIN` |
| A guest or member sees the owner's account | Your devices (any widget with an `"account"` right) is the owner's own sheet: its frames never go to a guest's or member's socket (`Display.attach ~reaches`), so they get no opener, no sheet and neither the account's name nor its devices. The `cloud.*`, `device.*` and `wifi.set` commands are owner only |
| A phone told to make the core post anywhere (SSRF through push) | Push subscriptions are accepted only for the known push services, and delivery follows no redirect |

A paired device has the owner's rights, as a guest does today (it can allow a consent card). It cannot pair other devices or revoke anyone but itself. Credentials persist across core restarts, unlike invitations, so an installed phone keeps working; revoke a device you no longer trust.

**Align with `docs/network.md`.** There a device is a principal enrolled from an existing device by a code or QR (§9.1), with a key of its own that signs its events, and revoked from any other device. Pairing here is that enrolment with a bearer credential in place of the key: when device keys land, `/pair` registers the device's public key instead of setting a cookie, and `device.paired` / `device.revoked` become the identity log's enrolment and revocation entries. When one daemon serves every project of a machine (network.md §3.0, the daemon is the node), pairing belongs to the daemon, not to a project: `.teaide/devices.json` and the VAPID key move to the daemon's store, and a paired phone reaches every project its person opens there.

## Saving

Co-editing does not write files. In the Code screen ⌘S calls `workspace.write_file` with the version the tab writes against as the base; if the file changed on disk since, the save is refused with `version_conflict` and the tab offers Overwrite or Reload. In the portal ⌘S still sends `file.save`, so the kernel's conflict check applies (`file_changed`) and the edit goes to the decision queue as a person's diff. Unsaved shared edits survive closing the tab and restarting the core: they live in the document's update log and come back when someone opens the same version again. A room stays open while anyone is in it, and newcomers join that same room (the relay used to reopen it from disk on every join, which lost the edits of people still connected).

## Shell pieces

| Piece | Role |
| --- | --- |
| `elements/js/collab.js` | The browser session: the feed socket, presence on `session`, document rooms, the folded people and threads. |
| `elements/js/collab-editor.js` | Binds `x-editor` to a room with `y-codemirror.next` (`yCollab`, its per-person `Y.UndoManager`), and draws comment spans, the selection's **Comment** button and the thread panel. |
| `elements/js/collab-canvas.js` | Draws other people's pointers on `x-canvas` in graph coordinates, and the comment notes on nodes. |
| `elements/js/collab-thread.js` | Threads as Carbon components: tiles, tags, text inputs, buttons, a modal. |
| `elements/collab_people.ml`, `elements/js/collab-people.js` | `x-people`: avatars, follow, invite. Property `here` in, event `people-follow` out. |
| `elements/collab_watchers.ml` | `x-watchers`: who else looks at or answers a queue item. Property `item`. |
| `elements/collab_comments.ml` | `x-comments`: the comment action on a widget card. Property `target`. |

## Wiring

The changes to files owned by other branches are in `docs/collaboration-wiring.patch`, against `main` at `e018a17`: `/collab/*` routing and guest tokens in `core/server`, the relay in `core/bin/main.ml` and the sandbox, the schema additions, the kernel's `wrong_channel`, the new events in `Board.elm` and `core/widgets/rows.ml`, Yjs in `x-editor` (an `undo` compartment in `editor.js`), the overlay on `x-canvas`, `x-people` and follow in `Main.elm`, `x-watchers` in `Queue.elm`, `wss://` in `connect.js`, the npm packages, and the decision and dev notes. `shell/src/Protocol.elm` is left out: the build regenerates it. Apply it with `git apply docs/collaboration-wiring.patch`, then `npm install`, `dune build`, `npm run kit`, `dune build`.

## Libraries

All MIT: `yjs` 13.6.33, `y-protocols` 1.0.7, `y-websocket` 3.1.0 (client only), `y-codemirror.next` 0.3.6, `lib0` 0.2.119, and `isomorphic.js` 0.2.5 under `lib0`. The relay is our own OCaml (about 1,250 lines with its interfaces), so no Node server runs next to the core.

## Decisions

- **Relay without a CRDT, plus a header reader.** The relay never merges. It reads update headers only to answer with a state vector; reading them wrong would only make clients resend.
- **Documents are named by file version.** People who open the same version share a room; a newer version is a new room. Seeding from disk happens once, in the core, so two people opening a file at the same time cannot both insert its text.
- **A separate feed for people and comments.** The comments are logged events, but their author must come from the socket's token, which `/ws` does not have. The feed reuses the protocol's frames and codecs.
- **Presence stamped by the server.** The relay overwrites `person` and `user` in every awareness state.
- **Invites in memory.** Same lifetime as the launch token; re-inviting rotates a person's link.
- **Comment UI as elements.** Threads are drawn by the collab elements from the feed, so the Elm shell only places `x-people`, `x-watchers` and `x-comments` and ignores the new events.

## Not done yet

- Update logs grow without compaction; a long-lived document replays every keystroke.
- Paired devices have the owner's command rights.
- Follow mode follows the screen, the Code screen's file and the portal, not the canvas camera.
- Comments on widgets are reachable from the widget grid; widgets drawn on the agents canvas get node comments instead.
- Private Ask threads are visible to guests of a live session (see "Ask threads").

## Tests

- `dune test`: `core/collab/test` checks the update reader and the state vector against updates written by Yjs itself (`yjs.json`), the seed byte for byte, awareness, documents, the store, people, threads and the feed's parsing.
- `dune test`: `test/pbt/machines` (no proposal ever holds an `IdentityFile`, `CertificateFile` or `IdentityAgent` value, a hashed host or a path under `~/.ssh`, from fixtures under a temp HOME; an ssh config yields each plain alias once with ssh's first values, through `Include`s, never a pattern or a `Match` block's; the palette ranks whole words, word starts and substrings before scattered letters), and `test/pbt/self` (the machine words).
- `cd test/e2e && node machines.mjs`: with `fixtures/fake-ssh.mjs` and a scratch HOME, "подключи меня по ssh" asks with the fixture's aliases, `work` is picked and allowed, `/work` is mounted, an agent's grep is one Search there, the link is cut, and the card and the next agent's step line say offline.
- `cd test/e2e && node threads.mjs`: Ask threads, two people in one thread with presence and a live turn, a sheet from another machine, the folder moved.
- `cd test/e2e && node mobile.mjs`: pairing a phone by the QR link and by a typed code, the refusals, the device cookie and the fingerprint file, push to the phone, the review loop on the phone, revocation closing its socket. `dune test`: `test/pbt/devices` (pairing) and `test/pbt/push` (Web Push).
- `cd test/e2e && node pwa.mjs`: the manifest and its start on the new Home, the service worker on the loopback address, the offline screen and its return, nothing under an iPhone's safe areas on Home and in Chats.
- `cd test/e2e && node collab.mjs`: two browser contexts on a real core. Presence for both, an invite link, follow mode, typing seen in the other editor within 500 ms, a remote caret, per-person undo, file, node and thread comments, who-is-looking in the queue, first answer wins, replay after a reload and after a core restart, a wrong token refused.

## Whose agent, where it thinks, who pays (market check, 2026-12-13)

The maintainer's question was whether a guest's agent should think on her own device or on the owner's.
- **Elsewhere, each person's agent runs on their own machine** and keeps "its skills, CLAUDE.md, memory and permissions intact" on their own plan (elvex, Commonly, Friday).
- **The other common model is the owner's account.** Replit bills collaborators' Agent work to the owner's credits. Cursor's team follow-ups run on the session creator's tokens, and its shared cloud agent link is view-only, which users complain about.
- **Team skills travel through the repository.** Claude Code plugin marketplaces and Cursor rules do this; personal skills stay with the person.
- **Research.** A CHI 2026 study (arXiv 2601.12134, 10 pairs) found a shared AI beats a private AI per person. It reduces miscommunication, is the least disruptive (2.71 vs 6.18) and gives more social presence. The authors recommend that AI output be visible to both partners and that a personal suggestion can be moved into the shared space.

**Decision (decided 2026-12-13): both ways, set per room.** Board L, states `agents` and `agents-bring`.
- **The room's agent:** the owner's agent, seen by all, paid by the owner. It answers others only on his API key; on his Claude or ChatGPT plan it answers only him.
- **People may bring their own:** the agent thinks on its owner's device, with their login or key, skills and memory, and its owner pays. On a login (a plan) it answers only its owner. Its tools act on the owner's project in its own lane, and its output is always in the room.
- **The owner sets the rules:**
  - who answers when code runs (me / its owner / allowed in its lane);
  - project skills on or off;
  - people's own skills allowed or not;
  - a spend cap.
- **A login is never lent, and a plan answers only its owner** (decisions.md, 2026-12-19). An agent on Asya's Claude or ChatGPT plan is brought taking requests from her alone (Ask me and Allowed need an API key, or a gateway's or cloud provider's credential), and Greg's own plan never answers a guest's words. Paying together means API keys in Pool.

## Who answers in a room (board L, `to` and `to-pick`, built 2026-12-14)

- **The To chip.** In a chat with two agents or more the composer leads with a To chip. Its default is the person's own agent, else the agent that answered last. Its list names each agent with where it thinks and who pays, then Everyone here. Words to an agent on someone else's plan are refused in the room with "This model runs on Asya's ChatGPT plan, which answers only Asya…"; only an agent on a key answers them. The choice is kept per chat in the person's own page.
- **No @ in the words.** `chat.say` carries `addressed`, the chosen agent's key, through the same room path as an @mention. Typing @Name, or picking an agent of the room in the @ picker, moves the chip and leaves the words. An @Name of a set-up agent that is not in the room still calls it in.
- **When it joins.** A brought agent's owner picks in Your agent: a summary (the default), the whole chat, or from now on. Every later turn reads what was said since its last one, and `room__read` reads any earlier message its owner may see. The owner's own lane agents read the same way, from a summary (docs/harness.md §9).
- **Everyone here.** The plan has no routing of its own yet, so `Rooms.heard` sends the words to the agent whose claim they touch most: its holds, then the words of its task's title. With no such claim, they go to the room's own agent (the owner's, thinking on his machine; a guest's words reach it only on his key), else to the first answerer.
