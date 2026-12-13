(** What a guest held to one chat may ask for. Every kind of command and reply is classified by name, so a kind added to
    the protocol does not compile until it is: the chat's own commands pass, its reads are narrowed to what it holds,
    and anything else is refused with what lies beyond the chat. *)

(** A read of the held chat through the agents integration, as a tool call or a watched source. *)
type call =
  | Chat_list  (** agents.window or agents.chats: answered with the held chat's row alone. *)
  | Chat_projects  (** agents.projects: answered with the chat's project alone. *)
  | Chat_thread  (** agents.chat of the held chat. *)
  | Chat_changes  (** agents.changes of the held chat. *)
  | Chat_tree  (** agents.chat_tree of the held chat: answered with the touched files and their folders. *)
  | Chat_file of Sight.Touched.t  (** agents.chat_file of a touched file. *)
  | Chat_search  (** agents.chat_search of the held chat: answered with lines of touched files. *)
  | Room_act  (** A plan or roles change in the held chat's room: answered as it is. *)

val call : Sight.held -> integration:string -> tool:string -> Yojson.Safe.t -> (call, Protocol.problem) result
val source : Sight.held -> string -> (call, Protocol.problem) result
val narrowed : Sight.held -> call -> Yojson.Safe.t -> Yojson.Safe.t

val command : Sight.held -> Protocol.command -> (Protocol.command, Protocol.problem) result
(** The command as it may run for the guest (a watch keeps only the chat's sources), or why it may not. *)

val reply : Sight.held -> called:(string -> call option) -> Protocol.reply -> Protocol.reply option
(** What of a reply reaches the guest; [called] names the read a tool call's answer is for. *)

val file : Sight.held -> string -> (Sight.Touched.t, Protocol.problem) result
(** A file the chat touched, by its path, or the refusal. *)

val room_file : Sight.held -> string -> (Sight.Touched.t, Protocol.problem) result
(** The file a shared document's name ([file:<path>@<version>]) opens, when the chat touched it. *)
