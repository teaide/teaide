(** A folder of this machine answered with teagent's scheme protocol, for another machine that mounts it over ssh
    (docs/collaboration.md, "Machines"), and that protocol as JSON for the daemons' control channel. Reads carry a
    version (the MD5 of the text) that Stat gives back without sending the text; Search runs here, near the files, so
    a grep sends one request and its matches, or [Cut] with why when it stops at 20,000 files or 2,000 matches or
    skips a file over 1 MiB (R-T181). A [Commit] writes every file to a temporary one and renames them all into place,
    or puts back what it renamed and writes nothing (R-T180). Paths stay inside the folder; [.git], [.teaide] and the well-known
    secret folders ([.ssh], [.gnupg], [.aws]) and [.netrc] are neither listed, searched, read nor written. *)

val answered : folder:string -> Scheme.request -> Scheme.response Lwt.t
val request_to_json : Scheme.request -> Yojson.Safe.t
val request_of_json : Yojson.Safe.t -> (Scheme.request, [> `Derived of Derived.fault ]) result
val response_to_json : Scheme.response -> Yojson.Safe.t
val response_of_json : Yojson.Safe.t -> (Scheme.response, [> `Derived of Derived.fault ]) result
