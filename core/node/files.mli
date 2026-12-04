(** A folder of this machine answered with teagent's scheme protocol, for another machine that mounts it over ssh
    (docs/collaboration.md, "Machines"), and that protocol as JSON for the daemons' control channel. Reads carry a
    version (the MD5 of the text) that Stat gives back without sending the text; Search runs here, near the files, so
    a grep sends one request and its matches. Paths stay inside the folder; [.git], [.teaide] and the well-known
    secret folders ([.ssh], [.gnupg], [.aws]) and [.netrc] are neither listed, searched, read nor written. *)

val answered : folder:string -> Scheme.request -> Scheme.response Lwt.t
val request_to_json : Scheme.request -> Yojson.Safe.t
val request_of_json : Yojson.Safe.t -> (Scheme.request, [> `Files of string ]) result
val response_to_json : Scheme.response -> Yojson.Safe.t
val response_of_json : Yojson.Safe.t -> (Scheme.response, [> `Files of string ]) result
