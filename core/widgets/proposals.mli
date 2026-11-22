(** The core-hosted [os] integration's workspace tool (docs/os.md §2.6, §6.1). [propose_layer {scope, source}] builds
    the stack with [source] as the main layer of [scope] ([person], [person_here] or [project]) apart from the running
    one, and when it builds puts it in the review queue as [layer.proposed], with what it changes on the desktop, the
    status bar before and after, and what the layer may now do that it could not; it answers the proposal's id, or the
    compiler's report. Only the person accepts or declines a proposal ([layer.accept], [layer.decline]), so proposing
    reads like a question: it changes nothing until then. *)

val host : Host.t -> Log.t -> session:Protocol.session_id -> Integration.Hub.t -> (unit, [> `Hub of Integration.Hub.problem ]) result
