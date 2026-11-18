let run root arguments =
  let output, input, errors = Unix.open_process_args_full "git" (Array.of_list ("git" :: "-C" :: root :: arguments)) (Unix.environment ()) in
  close_out input;
  let text = In_channel.input_all output in
  let complaint = match String.trim (In_channel.input_all errors) with "" -> String.trim text | said -> said in
  match Unix.close_process_full (output, input, errors) with
  | Unix.WEXITED 0 -> Ok text
  | _ -> Error ("git " ^ String.concat " " arguments ^ " не удался" ^ if complaint = "" then "" else ": " ^ complaint)

let lines text = List.filter (fun line -> line <> "") (String.split_on_char '\n' text)

let tools root =
  let chosen arguments = Result.bind (Files.paths arguments) (function [] -> Error "Нужен аргумент paths" | paths -> Ok paths) in
  let on_paths arguments command =
    Result.bind (chosen arguments) (fun paths ->
        Result.map (fun _ -> `Assoc [ ("paths", `List (List.map (fun path -> `String path) paths)) ]) (run root (command @ ("--" :: paths))))
  in
  let branch arguments key =
    Result.bind (Tool.needed arguments key) (fun name ->
        if name = "" || name.[0] = '-' then Error ("Неверное имя ветки: " ^ name) else Ok name)
  in
  let said output = Ok (`Assoc [ ("output", `String (String.trim output)) ]) in
  let file_pair path before after =
    `Assoc [ ("path", `String path); ("language", `String (Files.language path)); ("before", `String before); ("after", `String after) ]
  in
  let paths_field = Tool.required "paths" `String "Пути от корня проекта: JSON-массив строк или пути через перевод строки" in
  [
    {
      Tool.name = "git_status";
      about = "Текущая ветка и изменённые файлы рабочей копии.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map
            (fun output ->
              let branch, files =
                List.fold_left
                  (fun (branch, files) line ->
                    if String.starts_with ~prefix:"## " line then
                      (List.hd (String.split_on_char '.' (String.sub line 3 (String.length line - 3))), files)
                    else
                      let path =
                        let raw = String.sub line 3 (String.length line - 3) in
                        let rec arrow i = if i + 4 > String.length raw then None else if String.sub raw i 4 = " -> " then Some i else arrow (i + 1) in
                        Option.fold ~none:raw ~some:(fun i -> String.sub raw (i + 4) (String.length raw - i - 4)) (arrow 0)
                      in
                      let entry status staged = `Assoc [ ("path", `String path); ("status", `String status); ("staged", `String staged) ] in
                      let named = function 'A' -> "added" | 'D' -> "deleted" | 'R' -> "renamed" | _ -> "modified" in
                      let entries =
                        match (line.[0], line.[1]) with
                        | '?', _ -> [ entry "untracked" "no" ]
                        | index, worktree ->
                            List.filter_map
                              (fun (code, staged) -> if code = ' ' then None else Some (entry (named code) staged))
                              [ (index, "yes"); (worktree, "no") ]
                      in
                      (branch, List.rev_append entries files))
                  ("", []) (lines output)
              in
              `Assoc [ ("branch", `String branch); ("files", `List (List.rev files)) ])
            (run root [ "status"; "--porcelain=v1"; "-b"; "-uall" ]));
    };
    {
      name = "git_log";
      about = "Последние коммиты текущей ветки.";
      access = Tool.Reads;
      fields = [ Tool.optional "limit" `Integer "Сколько коммитов, по умолчанию 20" ];
      run =
        (fun arguments ->
          Result.map
            (fun output ->
              `Assoc
                [
                  ( "commits",
                    `List
                      (List.filter_map
                         (fun line ->
                           match String.split_on_char '\x1f' line with
                           | [ hash; author; date; refs; subject ] ->
                               Some
                                 (`Assoc
                                    [
                                      ("hash", `String hash);
                                      ("author", `String author);
                                      ("date", `String date);
                                      ("subject", `String subject);
                                      ( "refs",
                                        `List
                                          (List.concat_map
                                             (fun name ->
                                               match String.trim name with
                                               | "" -> []
                                               | name when String.starts_with ~prefix:"HEAD -> " name ->
                                                   [ `String "HEAD"; `String (String.sub name 8 (String.length name - 8)) ]
                                               | name -> [ `String name ])
                                             (String.split_on_char ',' refs)) );
                                    ])
                           | _ -> None)
                         (lines output)) );
                ])
            (run root
               [ "log"; "-n"; string_of_int (Tool.number arguments "limit" ~default:20); "--format=%h%x1f%an%x1f%ar%x1f%D%x1f%s" ]));
    };
    {
      name = "git_diff";
      about = "Файл в последнем коммите и в рабочей копии.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (Result.bind (Tool.needed arguments "path") Files.inside) (fun path ->
              let before = Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ]) in
              let after =
                match In_channel.with_open_bin (Filename.concat root path) In_channel.input_all with
                | exception Sys_error _ -> ""
                | text -> text
              in
              Ok (file_pair path before after)));
    };
    {
      name = "git_branches";
      about = "Локальные ветки и текущая.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Result.map
            (fun output ->
              let branches = lines output in
              let current = List.find_opt (String.starts_with ~prefix:"* ") branches in
              `Assoc
                [
                  ("current", `String (Option.fold ~none:"" ~some:(fun b -> String.sub b 2 (String.length b - 2)) current));
                  ("branches", `List (List.map (fun b -> `String (String.trim (String.sub b 2 (String.length b - 2)))) branches));
                ])
            (run root [ "branch"; "--list" ]));
    };
    {
      name = "git_diff_staged";
      about = "Файл в последнем коммите и в индексе (что войдёт в коммит).";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.map
            (fun path ->
              file_pair path (Result.value ~default:"" (run root [ "show"; "HEAD:" ^ path ])) (Result.value ~default:"" (run root [ "show"; ":" ^ path ])))
            (Result.bind (Tool.needed arguments "path") Files.inside));
    };
    {
      name = "git_stage";
      about = "Добавить файлы в индекс (git add).";
      access = Tool.Changes;
      fields = [ paths_field ];
      run = (fun arguments -> on_paths arguments [ "add"; "--all" ]);
    };
    {
      name = "git_unstage";
      about = "Убрать файлы из индекса, не трогая рабочую копию.";
      access = Tool.Changes;
      fields = [ paths_field ];
      run = (fun arguments -> on_paths arguments [ "restore"; "--staged" ]);
    };
    {
      name = "git_discard";
      about = "Отменить изменения рабочей копии; текущие файлы сначала уходят в корзину .teaide/trash.";
      access = Tool.Changes;
      fields = [ paths_field ];
      run =
        (fun arguments ->
          Result.bind (chosen arguments) (fun paths ->
              Result.map
                (fun trashed ->
                  `Assoc
                    [
                      ("paths", `List (List.map (fun path -> `String path) paths));
                      ("trash", `List (List.map (fun (path, target) -> `Assoc [ ("path", `String path); ("trash", `String target) ]) trashed));
                    ])
                (List.fold_right
                   (fun path rest ->
                     Result.bind rest (fun rest ->
                         let kept =
                           match Unix.lstat (Filename.concat root path) with
                           | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Ok rest
                           | _ -> Result.map (fun target -> (path, target) :: rest) (Files.trash root path)
                         in
                         Result.bind kept (fun kept ->
                             match run root [ "ls-files"; "--error-unmatch"; "--"; path ] with
                             | Error _ -> Ok kept
                             | Ok _ -> Result.map (fun _ -> kept) (run root [ "restore"; "--"; path ]))))
                   paths (Ok []))));
    };
    {
      name = "git_commit";
      about = "Закоммитить индекс с сообщением.";
      access = Tool.Changes;
      fields = [ Tool.required "message" `String "Сообщение коммита" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "message") (fun message ->
              if String.trim message = "" then Error "Пустое сообщение коммита"
              else
                Result.bind (run root [ "commit"; "-m"; message ]) (fun _ ->
                    Result.bind (run root [ "log"; "-1"; "--format=%h%x1f%s" ]) (fun output ->
                        match String.split_on_char '\x1f' (String.trim output) with
                        | [ hash; subject ] -> Ok (`Assoc [ ("hash", `String hash); ("subject", `String subject) ])
                        | _ -> Error "Коммит создан, но прочитать его не удалось"))));
    };
    {
      name = "git_checkout";
      about = "Переключиться на ветку.";
      access = Tool.Changes;
      fields = [ Tool.required "branch" `String "Имя ветки" ];
      run =
        (fun arguments ->
          Result.bind (branch arguments "branch") (fun name ->
              Result.map (fun _ -> `Assoc [ ("branch", `String name) ]) (run root [ "switch"; name ])));
    };
    {
      name = "git_create_branch";
      about = "Создать ветку от текущего коммита и переключиться на неё.";
      access = Tool.Changes;
      fields = [ Tool.required "name" `String "Имя новой ветки" ];
      run =
        (fun arguments ->
          Result.bind (branch arguments "name") (fun name ->
              Result.map (fun _ -> `Assoc [ ("branch", `String name) ]) (run root [ "switch"; "-c"; name ])));
    };
    {
      name = "git_stash";
      about = "Спрятать незакоммиченные изменения (git stash).";
      access = Tool.Changes;
      fields = [];
      run = (fun _ -> Result.bind (run root [ "stash"; "push" ]) said);
    };
    {
      name = "git_stash_pop";
      about = "Вернуть последние спрятанные изменения (git stash pop).";
      access = Tool.Changes;
      fields = [];
      run = (fun _ -> Result.bind (run root [ "stash"; "pop" ]) said);
    };
    {
      name = "git_blame";
      about = "Кто и в каком коммите последним менял каждую строку файла.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (Result.bind (Tool.needed arguments "path") Files.inside) (fun path ->
              Result.map
                (fun output ->
                  let authors = Hashtbl.create 16 and dates = Hashtbl.create 16 in
                  let _, rows =
                    List.fold_left
                      (fun (commit, rows) line ->
                        match (line.[0], String.index_opt line ' ') with
                        | '\t', _ ->
                            let hash, number = Option.value ~default:("", 0) commit in
                            ( commit,
                              `Assoc
                                [
                                  ("line", `Int number);
                                  ("hash", `String (String.sub hash 0 (min 7 (String.length hash))));
                                  ("author", `String (Option.value ~default:"" (Hashtbl.find_opt authors hash)));
                                  ("date", `String (Option.value ~default:"" (Hashtbl.find_opt dates hash)));
                                  ("text", `String (String.sub line 1 (String.length line - 1)));
                                ]
                              :: rows )
                        | _, Some space -> (
                            let key = String.sub line 0 space and value = String.sub line (space + 1) (String.length line - space - 1) in
                            let hash = Option.fold ~none:"" ~some:fst commit in
                            match (key, String.split_on_char ' ' value) with
                            | "author", _ -> Hashtbl.replace authors hash value; (commit, rows)
                            | "author-time", _ ->
                                let t = Unix.gmtime (Option.value ~default:0. (Float.of_string_opt value)) in
                                Hashtbl.replace dates hash (Printf.sprintf "%04d-%02d-%02d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday);
                                (commit, rows)
                            | _, _ :: final :: _ when String.length key = 40 || String.length key = 64 ->
                                (Some (key, Option.value ~default:0 (int_of_string_opt final)), rows)
                            | _ -> (commit, rows))
                        | _, None -> (commit, rows))
                      (None, []) (lines output)
                  in
                  `Assoc [ ("lines", `List (List.rev rows)) ])
                (run root [ "blame"; "--porcelain"; "--"; path ])));
    };
    {
      name = "git_show";
      about = "Коммит: автор, дата, заголовок и изменённые файлы.";
      access = Tool.Reads;
      fields = [ Tool.required "hash" `String "Хэш или ссылка на коммит" ];
      run =
        (fun arguments ->
          Result.bind (Tool.needed arguments "hash") (fun hash ->
              if hash = "" || hash.[0] = '-' then Error ("Неверный коммит: " ^ hash)
              else
                Result.bind (run root [ "show"; "--no-patch"; "--format=%h%x1f%an%x1f%ar%x1f%s"; hash; "--" ]) (fun header ->
                    Result.bind (run root [ "diff-tree"; "--root"; "--no-commit-id"; "-r"; "-M"; "--name-status"; hash; "--" ]) (fun changes ->
                        match String.split_on_char '\x1f' (String.trim header) with
                        | [ hash; author; date; subject ] ->
                            let named code =
                              match code.[0] with
                              | 'A' -> "added"
                              | 'D' -> "deleted"
                              | 'R' -> "renamed"
                              | 'C' -> "copied"
                              | _ -> "modified"
                            in
                            Ok
                              (`Assoc
                                 [
                                   ("hash", `String hash);
                                   ("author", `String author);
                                   ("date", `String date);
                                   ("subject", `String subject);
                                   ( "files",
                                     `List
                                       (List.filter_map
                                          (fun line ->
                                            match String.split_on_char '\t' line with
                                            | code :: first :: rest ->
                                                Some
                                                  (`Assoc
                                                     [ ("path", `String (List.fold_left (fun _ name -> name) first rest)); ("status", `String (named code)) ])
                                            | _ -> None)
                                          (lines changes)) );
                                 ])
                        | _ -> Error ("Не удалось прочитать коммит " ^ hash)))));
    };
  ]
