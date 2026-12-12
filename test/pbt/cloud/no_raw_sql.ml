let () =
  let files = List.tl (Array.to_list Sys.argv) in
  let forbidden =
    Re.compile
      (Re.alt
         [
           Re.Perl.re "Sqlite3\\.(exec|exec_no_headers|exec_not_null|exec_not_null_no_headers|prepare|prepare_tail|step|bind)\\b";
           Re.Perl.re "Sqlgg_sqlite3\\.(execute|select|select_one|select_one_maybe|prepare|with_stmt)\\b";
           Re.Perl.re "\"[^\"]*\\b(SELECT|INSERT INTO|UPDATE|DELETE FROM|CREATE TABLE|CREATE INDEX|DROP TABLE|ALTER TABLE|PRAGMA)\\b";
         ])
  in
  let found =
    List.concat_map
      (fun file ->
        let lines = String.split_on_char '\n' (In_channel.with_open_bin file In_channel.input_all) in
        List.filter_map (fun (number, line) -> Option.map (fun _ -> Printf.sprintf "%s:%d: %s" file number (String.trim line)) (Re.exec_opt forbidden line))
          (List.mapi (fun at line -> (at + 1, line)) lines))
      files
  in
  match (List.exists (fun file -> Filename.basename file = "store.ml") files, found) with
  | false, _ ->
      prerr_endline "no_raw_sql: cloud/server/store.ml was not among the files checked";
      exit 1
  | true, [] -> Printf.printf "no raw SQL in %d hand-written files of cloud/server\n" (List.length files)
  | true, found ->
      prerr_endline "SQL belongs in cloud/server/sql/*.sql, where sqlgg checks it; found in hand-written OCaml:";
      List.iter prerr_endline found;
      exit 1
