type place = File of string | Temporary
type error = Failed of string
type t = { place : place; lock : Mutex.t; mutable raw : Sqlite3.db; mutable connection : [ `RO | `WR ] Statements.Sql.connection }

let report = function
  | Sqlgg_sqlite3.Oops report | Sqlite3.Error report | Sqlite3.SqliteError report | Sqlite3.InternalError report | Sys_error report -> Some report
  | _ -> None

let connected place =
  let at path =
    let raw = Sqlite3.db_open path in
    Sqlite3.busy_timeout raw 5000;
    let connection = Statements.Sql.create_cached_connection raw in
    match
      List.iter
        (fun create -> ignore (create connection))
        [
          Statements.Db.create_texts; Statements.Db.create_trees; Statements.Db.create_files; Statements.Db.create_index_files_by_body; Statements.Db.create_outlined; Statements.Db.create_index_outlined_by_name;
          Statements.Db.create_index_outlined_by_body; Statements.Db.create_symbols; Statements.Db.create_index_symbols_by_name; Statements.Db.create_index_symbols_by_body;
        ]
    with
    | () -> (raw, connection)
    | exception problem ->
        ignore (Sqlite3.db_close raw);
        raise problem
  in
  let temporary () = at "" in
  match place with
  | Temporary -> temporary ()
  | File path -> (
      let rec made directory = match Sys.file_exists directory with true -> () | false -> made (Filename.dirname directory); Sys.mkdir directory 0o755 in
      let first () =
        made (Filename.dirname path);
        at path
      in
      match first () with
      | opened -> opened
      | exception problem when Option.is_some (report problem) -> (
          match
            Sys.remove path;
            at path
          with
          | opened -> opened
          | exception problem when Option.is_some (report problem) -> temporary ()))

let opened place =
  let raw, connection = connected place in
  { place; lock = Mutex.create (); raw; connection }

let renewed t =
  match Sqlite3.errcode t.raw with
  | CORRUPT | NOTADB ->
      Statements.Sql.clear_cache t.connection;
      ignore (Sqlite3.db_close t.raw);
      (match t.place with File path when Sys.file_exists path -> Sys.remove path | File _ | Temporary -> ());
      let raw, connection = connected t.place in
      t.raw <- raw;
      t.connection <- connection
  | _ -> ()

let reading t ~none read =
  Mutex.protect t.lock (fun () ->
      match read t.connection with
      | value -> value
      | exception problem when Option.is_some (report problem) ->
          Option.iter (fun said -> prerr_endline ("teaide: the code index did not read: " ^ said)) (report problem);
          renewed t;
          none)

let writing t write =
  Mutex.protect t.lock (fun () ->
      let run statement = match Sqlite3.exec t.raw statement with OK -> () | _ -> raise (Sqlgg_sqlite3.Oops (statement ^ ": " ^ Sqlite3.errmsg t.raw)) in
      match
        run "BEGIN IMMEDIATE";
        let value = write t.connection in
        run "COMMIT";
        value
      with
      | value -> Ok value
      | exception problem -> (
          let backtrace = Printexc.get_raw_backtrace () in
          let code = Sqlite3.errcode t.raw in
          (match code with CORRUPT | NOTADB -> renewed t | _ -> ignore (Sqlite3.exec t.raw "ROLLBACK"));
          match report problem with
          | Some said -> Error (`Database (Failed said))
          | None -> Printexc.raise_with_backtrace problem backtrace))
