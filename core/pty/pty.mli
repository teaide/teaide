(** The [/pty/new?cols=&rows=&cwd=] and [/pty/<id>] sockets: a browser's terminal, relayed to a session of the [terminal]
    integration through the stream port its [pty_stream] tool names, so keys and output never wait for a poll.

    Binary frames carry the terminal's bytes both ways. Text frames carry JSON: out [{"attached":{"id","title"}}] first,
    [{"exited":{"code"}}] when the program ends and [{"refused":{"code","said"}}] when there is no session
    (code [untrusted] until the person lets TeaIDE run code from the folder); in
    [{"resize":{"cols","rows"}}] and [{"close":{}}], which ends the session. A fresh session
    whose browser goes before it is told [attached] is ended too: nobody could come back to it. *)

val route : Integration.Hub.t -> path:string -> query:(string * string) list -> (Collab.Socket.t -> unit Lwt.t) option
