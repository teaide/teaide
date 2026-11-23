(** A pull request as the review queue keeps it, parsed once from what the GitHub MCP server answers (the shapes of
    github/github-mcp-server's [pull_request_read]): its revision, author and attribution, who asked for it and the
    task when the pull request says so, its checks, linked issues, commits, files with their patches, and review
    threads. [key] is the id of pull request [number] of [repository] ([owner/name]); [linked] reads the issues a
    body closes ([Fixes #94], [Closes #88], [Resolves #3]), in the order they appear. *)

(** What GitHub answered about one pull request, one value per [pull_request_read] method. *)
type answers = {
  pull : Yojson.Safe.t;  (** [get] *)
  files : Yojson.Safe.t;  (** [get_files] *)
  commits : Yojson.Safe.t;  (** [get_commits] *)
  checks : Yojson.Safe.t;  (** [get_check_runs] *)
  statuses : Yojson.Safe.t;  (** [get_status] *)
  threads : Yojson.Safe.t;  (** [get_review_comments] *)
  issues : Protocol.linked_issue list;  (** The issues its body closes, with their titles. *)
}

(** Why an answer is not a pull request. *)
type error = Misshaped of { part : string; found : string }

val key : repository:string -> int -> Protocol.pull_id

val linked : string -> int list

val parse : repository:string -> answers -> (Protocol.pull_snapshot, [> `Snapshot of error ]) result
