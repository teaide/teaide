(** Things named in a person's words and what the words do to them, with no model (docs/self.md, "How a name is
    resolved"). A sentence is a verb (show, open, hide, move, focus, follow, switch, and the Russian ones), a phrase
    that names something, and for a move a side (left, right, bottom). The phrase resolves, cheapest first: a
    [teaide:] ref; a pointing word ("this", "it", "это", the person's own), read from the person's focus, then the last
    thing named in this conversation, then the last named anywhere, the first of them the verb can act on; what
    someone has open ("what Mira has open"); an exact name; a kind word with a name or with words of what it shows
    ("агента Sentry issue", "Mira's comment", "the chart with deploys"); a misspelt name within the bound; a name's
    beginning ("the Sentry panel", "видже"); words of what one thing shows. Every step counts only the things the verb
    can act on. Two to four candidates make one question with each as an answer; anything else is left to the model
    with a slice of the map ([Slice]). "What is open" ("что у меня открыто") lists what is open and where. *)

(** Whose shells open what words name: the speaker's own, or everyone's when the words say so ("for everyone",
    "покажи всем"). *)
type reach = Speaker | Everyone

(** What words came to: what to tell the person, the operations, and whose shells open what they name. *)
type summoned = { said : string; ops : Protocol.arrangement_op list; reach : reach }

(** Which machine words that connect name: none, so the person is asked where, or one by its alias or as ssh is given it. *)
type machine = Unnamed | Named of string

(** Words about the project's toolchain: which it is ("which toolchain"), or an opam switch to use ("use switch test54"). *)
type toolchain = Which_toolchain | Use_switch of string

(** One thing done, one question between the things the words may mean, each answer with what it does, a machine
    to connect to over ssh ("подключи меня к work по ssh", "connect to build-box"), with the folder the words name and
    whether agents may write there, or a name whose definition to open ("where is parse_select defined", "найди
    определение Index.built"), as code calls it, or words about the project's toolchain. *)
type reading =
  | Summoned of summoned
  | Asked of { question : string; choices : (string * summoned) list }
  | Connecting of { machine : machine; path : string option; access : Protocol.machine_access }
  | Defining of string
  | Toolchain of toolchain

(** Which things a phrase names: one, several (at least two), or none the words can tell. *)
type resolved = Found of Catalogue.entry | Between of Catalogue.entry * Catalogue.entry * Catalogue.entry list | Unknown

type matching = Names_only | Names_and_descriptions

val resolve : ?matching:matching -> Catalogue.t -> within:Protocol.goal_id option -> Catalogue.action -> string -> resolved

(** The kinds the words of a phrase name ("терминал", "threads", "бюджет"), none when they name no kind. *)
val kinds_named : string -> Ref.kind list

(** What an action does to an entry, moved to [side] when the words name one; none when the action cannot act on it. *)
val acting : reach -> Catalogue.entry -> Catalogue.action -> Protocol.dock_side option -> summoned option

(** How a kind is called in a question's answers. *)
val noun : Ref.kind -> string

val read : Catalogue.t -> within:Protocol.goal_id option -> string -> reading option

val opening_project : string -> string option

(** How far words reach, whatever they do. *)
val reach : string -> reach

(** Who is shown what words open: the speaker, or everyone; no audience when no person spoke them. *)
val audience : reach -> Protocol.steerer option -> Protocol.audience option
