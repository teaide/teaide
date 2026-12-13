(** The agents in one chat: the model the chat answers with, then every other model its agents ran on, once each
    under the name people know it by. Only what [Sight] holds of the chat counts, so a guest held to it sees these
    agents and none of another chat's. Every model counts the same; a maker's mark is only how its face is drawn. *)

(** The maker whose mark a model's face shows. *)
type brand = Anthropic | Openai | Alibaba

(** An agent of the chat: the name people know its model by, the model as named, and its maker's mark when known. *)
type t = { name : string; model : string; brand : brand option }

(** The chat's agents, given the model it answers with (its chosen model, else the one that answered last). *)
val in_chat : Room.t -> mark:string option -> Protocol.event list -> t list
