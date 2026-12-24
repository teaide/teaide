(** Symbols for the index from the language servers of the [lsp] integration: [lsp_status] says which servers run or
    are installed (not through npx), and [lsp_file_symbols] reads the files in their languages that have no symbols
    yet, 50 a call. What fails leaves the files as they were, lexical. *)

(** Writes to the index the symbols the servers give, through [ask], which calls one of the [lsp] integration's tools. *)
val collected : Index.t -> ask:(tool:string -> Yojson.Safe.t -> (Yojson.Safe.t, string) result) -> unit
