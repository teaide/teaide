(** [teaide app …] (docs/store.md): packing, keys, signing, installing, updating, removing and publishing apps, with
    no core running. Installs, updates and removals are journaled in [<config>/apps/.teaide/log/events.jsonl]. *)

val run : config:string -> author:string -> Node.Cli.app -> Verbs.ending Lwt.t
