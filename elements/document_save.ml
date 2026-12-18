(** Immutable CodeMirror snapshots, retained without copying document text. *)
type document
external equal : document -> document -> bool = "eq" [@@mel.send]

type revision = Empty | Loaded of document | Saving of document option * document
type standing = Clean | Dirty

type t = {
  loaded : (document -> unit [@u]);
  saving : (document -> unit [@u]);
  saved : (document -> unit [@u]);
  changed : (document -> unit [@u]);
  standing : (document -> string [@u]);
  current : (unit -> string [@u]);
}

let create notify =
  let revision = ref Empty and last = ref Clean in
  let baseline () = match !revision with Empty -> None | Loaded doc -> Some doc | Saving (before, _) -> before in
  let status doc = match baseline () with Some before when not (equal doc before) -> Dirty | _ -> Clean in
  let word = function Clean -> "clean" | Dirty -> "dirty" in
  let report next =
    last := next;
    notify (word next)
  in
  let changed doc =
    let next = status doc in
    if next <> !last then report next
  in
  { loaded = (fun [@u] doc -> revision := Loaded doc; changed doc);
    saving = (fun [@u] doc -> revision := Saving (baseline (), doc));
    saved = (fun [@u] doc ->
      let written = match !revision with Saving (_, sent) -> sent | Empty | Loaded _ -> doc in
      revision := Loaded written;
      report (status doc));
    changed = (fun [@u] doc -> changed doc);
    standing = (fun [@u] doc -> word (status doc));
    current = (fun [@u] () -> word !last) }
