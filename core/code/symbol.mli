(** A definition a language server reports in a file: its name, its kind as LSP names it ([function], [module],
    [typeParameter] and so on), the detail the server adds (often a type, maybe empty), the line it starts on (from 1)
    and how deep it is nested (0 at the top of the file). *)
type t = { name : string; kind : string; detail : string; line : int; depth : int }

(** One file a server read: its path, the server's name, and its symbols, at most 1 000. *)
type file = { path : string; server : string; symbols : t list }

(** The files a server read, from what [lsp_file_symbols] answered; a file no server read is left out. *)
val files : Yojson.Safe.t -> file list
