module Settled = struct
  include Sqlgg_sqlite3
  module IO = Sqlgg_io.Blocking

  let settled ((statement, sql, db) as prepared) run =
    let value = Fun.protect ~finally:(fun () -> ignore (Sqlite3.reset statement)) (fun () -> run prepared) in
    match Sqlite3.errcode db with
    | OK | ROW | DONE -> value
    | code -> raise (Oops (Printf.sprintf "%s: %s" (Sqlite3.Rc.to_string code) sql))

  let select_with_stmt prepared set_params callback = settled prepared (fun prepared -> Sqlgg_sqlite3.select_with_stmt prepared set_params callback)
  let select_one_with_stmt prepared set_params convert = settled prepared (fun prepared -> Sqlgg_sqlite3.select_one_with_stmt prepared set_params convert)
  let select_one_maybe_with_stmt prepared set_params convert = settled prepared (fun prepared -> Sqlgg_sqlite3.select_one_maybe_with_stmt prepared set_params convert)
  let execute_with_stmt prepared set_params = settled prepared (fun prepared -> Sqlgg_sqlite3.execute_with_stmt prepared set_params)
end

module Sql =
  Sqlgg_stmt_cache.Make
    (struct
      let max_cache_size = 64
      let ttl_seconds = None
    end)
    (Settled)

module Db = Code_sql.Make (Sql)
