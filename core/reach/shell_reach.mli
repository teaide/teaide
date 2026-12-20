(** What a shell script sent to the terminal can do, read from its text (docs/decisions.md, D111). It only reads when
    every command in it is one TeaIDE knows reads, every redirect writes to [/dev/null], a descriptor or a temp folder
    the script made with [mktemp] (and exits if it could not), and nothing in it is shell this reading does not
    follow. Anything else changes: unknown means change. This is the consent card's word; the sealed run is what
    enforces it. *)

(** The first thing in a script that this reading does not know only reads. *)
type change =
  | Writes_into of string  (** A redirect, [touch], [mkdir] or [tee] into this path. *)
  | Removes of string  (** [rm], [rmdir] or [unlink] of this path. *)
  | Moves of string  (** [cp], [mv], [ln] or [install] onto this path. *)
  | Temp_outside of string  (** [mktemp] with this template, outside [$TMPDIR]. *)
  | Git_writes of string  (** A git subcommand that writes, or git with no subcommand TeaIDE knows reads. *)
  | Sqlite_unchecked  (** [sqlite3] that may write: no [-readonly], another flag, a query that writes, or queries it cannot read. *)
  | Runs of string  (** A program TeaIDE does not know only reads, such as [_build/default/src/cli.exe]. *)
  | Unfollowed of string  (** Shell this reading does not follow, such as backquotes or an unquoted here-document. *)

type t = Reads | Changes of change

val of_script : string -> t

(** The change in words, after "it changes something:", such as "it runs _build/default/src/cli.exe". *)
val said : change -> string

(** A place where a computer keeps keys, sign-ins, histories or what a person browsed, as teagent's sealed shell
    withholds them: a folder or file of the home folder, [/proc], or a [.env] file in any folder (docs/decisions.md, "Home
    reads that ask"). *)
module Secret : sig
  type t =
    | Ssh
    | Gnupg
    | Aws
    | Azure
    | Gcloud
    | Kube
    | Docker
    | Gh
    | Hub
    | One_password
    | Netrc
    | Npmrc
    | Pypirc
    | Git_credentials
    | Cargo_credentials
    | Cargo_credentials_toml
    | Gem_credentials
    | Vault_token
    | Terraform_credentials
    | Password_store
    | Teagent
    | Claude
    | Claude_state
    | Codex
    | Teaide_config
    | Teaide_state
    | Bash_history
    | Zsh_history
    | Python_history
    | Keychains
    | Keyrings
    | Chrome
    | Firefox
    | Brave
    | Edge
    | Arc
    | Safari
    | Cookies
    | Mail
    | Messages
    | Firefox_linux
    | Chrome_linux
    | Chromium_linux
    | Brave_linux
    | Processes  (** [/proc], where a process's environment can be read. *)
    | Dotenv  (** A file whose name begins [.env], in any folder. *)

  val all : t list

  (** Where it is: under the home folder, such as [.ssh] or [Library/Keychains]; [/proc]; or [.env], a name's start. *)
  val path : t -> string
end

(** What a script that only reads would show the model that the person has not shared by opening a project. *)
type private_read =
  | Secret of { secret : Secret.t; path : string }  (** A file in one of the secret places, as the person names it. *)
  | Around_secret of { secret : Secret.t; folder : string }  (** A search through a folder that holds a secret place. *)
  | Environment  (** The environment's variables: [env], [printenv], [set] alone, or a variable the script did not set. *)
  | Personal of string  (** The contents of a file in the home folder outside the person's projects and git checkouts. *)
  | Unplaced of string  (** A path this reading cannot place, such as one a variable names. *)

type exposure = Shareable | Private of private_read

(** Where a home command starts, and what is the person's to read freely. *)
type ground = {
  home : string;  (** The folder a command starts in, which [~] and [$HOME] name. *)
  projects : string list;  (** The person's projects: the one open, the projects folder, and those TeaIDE lists. *)
}

(** What a reading opens: a script {!of_script} reads as [Reads], a file's contents, the names in a folder, all that
    lies under a folder, a string a call carries (read as a file when it starts at [~] or [/] and else as a script whose
    unplaced paths are let be), or a script a sealed shell runs in its own copy of a folder, whose files are its own. A
    path starts at [~] or [/], or else in the home folder. *)
type reading =
  | Script of string
  | Contents of string
  | Names of string
  | Tree of string
  | Mention of string
  | Contained of { folder : string; script : string }

(** What a reading would show (docs/decisions.md, "Home reads that ask"): files of the person's projects, git checkouts
    and the system, names and sizes outside them, and what the system says of itself are [Shareable]; a secret place,
    the environment, a file's contents elsewhere in the home folder, or a path it cannot place are [Private]. A glob is
    matched against the folders it names; a path that names nothing reads nothing. *)
val exposure : ground -> reading -> exposure

(** The private read in words, after "Run … on this computer?", such as "it reads ~/.ssh/config, where …". *)
val told : private_read -> string

