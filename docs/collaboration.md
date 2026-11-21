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
- The owner invites from the header (**Invite**, a name, **Create link**). The core mints a 32-byte token for that person and answers with `http://127.0.0.1:<port>/?token=…`. Inviting the same name again gives the same person a fresh link and voids the old one.
- Tokens live only in memory: every link dies when the core restarts, like the launch token. People themselves (id, name, colour) are in the log, so comments keep their authors.
- Colours go round Carbon's tag palette: purple, teal, cyan, magenta, green, blue, red, gray.
- A guest can do in the UI everything the owner can, and every effect runs on the owner's machine. Invite only people you would let type in your terminal.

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

## Remote access

To work on your own other machine, use `teaide remote user@host[:path]` (`docs/dev.md`): your ssh carries a loopback port here to that machine's daemon and its projects, so this section's tunnels are for letting other people in.

The core listens on `127.0.0.1` only, on a random port, and nothing here opens another listener. To let someone on another machine in, carry their traffic to that loopback port through something that authenticates them first. The token is still required on every socket, and the `Origin` check still applies.

### SSH tunnel

The guest forwards the **same** port number, so that the page's origin is still `http://127.0.0.1:<port>`:

```
ssh -N -L <port>:127.0.0.1:<port> owner@owner-host
```

Then they open the invite link as it is. Nothing is exposed beyond the SSH server, which already authenticates them. This also works over a tailnet with Tailscale SSH.

### Tailscale Serve

`tailscale serve` publishes a local port as HTTPS on the tailnet only, behind the tailnet's identity and ACLs:

```
export TEAIDE_ORIGIN=https://owner-host.your-tailnet.ts.net
teaide ~/project                      # prints http://127.0.0.1:<port>/?token=…
tailscale serve --bg http://127.0.0.1:<port>
```

`TEAIDE_ORIGIN` is opt-in. It adds exactly that `https://` origin to the `Origin` check, and invite links are minted with it. Plain `http://` and origins with a path are refused at start. The browser then speaks `wss://` to Tailscale, which forwards to the loopback port.

Never use `tailscale funnel`, an `ngrok`-style public tunnel or a forward bound to `0.0.0.0`: a token in a URL is all that would stand between the internet and a shell. Turn the tunnel off when the session ends (`tailscale serve reset`).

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
- Guests have the owner's command rights.
- Follow mode follows the screen, the Code screen's file and the portal, not the canvas camera.
- Comments on widgets are reachable from the widget grid; widgets drawn on the agents canvas get node comments instead.
- Private Ask threads are visible to guests of a live session (see "Ask threads").

## Tests

- `dune test`: `core/collab/test` checks the update reader and the state vector against updates written by Yjs itself (`yjs.json`), the seed byte for byte, awareness, documents, the store, people, threads and the feed's parsing.
- `cd test/e2e && node threads.mjs`: Ask threads, two people in one thread with presence and a live turn, a sheet from another machine, the folder moved.
- `cd test/e2e && node collab.mjs`: two browser contexts on a real core. Presence for both, an invite link, follow mode, typing seen in the other editor within 500 ms, a remote caret, per-person undo, file, node and thread comments, who-is-looking in the queue, first answer wins, replay after a reload and after a core restart, a wrong token refused.
