(** The local port the core relays browser terminals through. A client sends ["KEY ID\n"], then frames go both ways:
    a kind byte, a 4-byte big-endian length and the payload. The server sends ['a'] and the session's title first, then
    ['o'] output (the replay first) and ['x'] the exit code once, or only ['u'] for an unknown session; the client sends ['i'] input and ['s'] a size as ["COLS ROWS"]. *)

type t = private { port : int; key : string }

val start : find:(string -> Session.t option) -> (t, [> `Stream of Unix.error ]) result
