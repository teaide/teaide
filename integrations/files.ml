let skipped = [ ".git"; "_build"; "node_modules"; ".teaide"; "_opam"; "dist" ]

let inside path =
  if path = "" || not (Filename.is_relative path) || List.mem ".." (String.split_on_char '/' path) then
    Error ("Путь вне проекта: " ^ path)
  else Ok path

let editable path =
  Result.bind (inside path) (fun path ->
      match List.filter (fun part -> part <> "" && part <> ".") (String.split_on_char '/' path) with
      | [] -> Error ("Путь указывает на корень проекта: " ^ path)
      | parts when List.mem ".git" parts -> Error ("Папку .git менять нельзя: " ^ path)
      | parts -> Ok (String.concat "/" parts))

let paths arguments =
  let given =
    match Yojson.Safe.Util.member "paths" arguments with
    | `Null -> Ok []
    | `String text -> Ok (List.filter (fun path -> path <> "") (List.map String.trim (String.split_on_char '\n' text)))
    | `List items ->
        List.fold_right
          (fun item rest ->
            Result.bind rest (fun rest ->
                Option.to_result ~none:"В paths нужны строки" (Option.map (fun path -> path :: rest) (Yojson.Safe.Util.to_string_option item))))
          items (Ok [])
    | _ -> Error "paths: нужен список путей"
  in
  Result.bind given (fun given ->
      List.fold_right (fun path rest -> Result.bind rest (fun rest -> Result.map (fun path -> path :: rest) (editable path))) given (Ok []))

let sha256 text =
  let mask = 0xFFFFFFFF in
  let rotate x n = ((x lsr n) lor (x lsl (32 - n))) land mask in
  let rounds =
    [|
      0x428a2f98; 0x71374491; 0xb5c0fbcf; 0xe9b5dba5; 0x3956c25b; 0x59f111f1; 0x923f82a4; 0xab1c5ed5; 0xd807aa98; 0x12835b01; 0x243185be;
      0x550c7dc3; 0x72be5d74; 0x80deb1fe; 0x9bdc06a7; 0xc19bf174; 0xe49b69c1; 0xefbe4786; 0x0fc19dc6; 0x240ca1cc; 0x2de92c6f; 0x4a7484aa;
      0x5cb0a9dc; 0x76f988da; 0x983e5152; 0xa831c66d; 0xb00327c8; 0xbf597fc7; 0xc6e00bf3; 0xd5a79147; 0x06ca6351; 0x14292967; 0x27b70a85;
      0x2e1b2138; 0x4d2c6dfc; 0x53380d13; 0x650a7354; 0x766a0abb; 0x81c2c92e; 0x92722c85; 0xa2bfe8a1; 0xa81a664b; 0xc24b8b70; 0xc76c51a3;
      0xd192e819; 0xd6990624; 0xf40e3585; 0x106aa070; 0x19a4c116; 0x1e376c08; 0x2748774c; 0x34b0bcb5; 0x391c0cb3; 0x4ed8aa4a; 0x5b9cca4f;
      0x682e6ff3; 0x748f82ee; 0x78a5636f; 0x84c87814; 0x8cc70208; 0x90befffa; 0xa4506ceb; 0xbef9a3f7; 0xc67178f2;
    |]
  in
  let length = String.length text in
  let padded = Bytes.make ((((length + 8) / 64) + 1) * 64) '\000' in
  Bytes.blit_string text 0 padded 0 length;
  Bytes.set padded length '\x80';
  Bytes.set_int64_be padded (Bytes.length padded - 8) (Int64.of_int (length * 8));
  let state = [| 0x6a09e667; 0xbb67ae85; 0x3c6ef372; 0xa54ff53a; 0x510e527f; 0x9b05688c; 0x1f83d9ab; 0x5be0cd19 |] in
  let words = Array.make 64 0 in
  for block = 0 to (Bytes.length padded / 64) - 1 do
    for i = 0 to 15 do
      words.(i) <- Int32.to_int (Bytes.get_int32_be padded ((block * 64) + (i * 4))) land mask
    done;
    for i = 16 to 63 do
      let low = words.(i - 15) and high = words.(i - 2) in
      let s0 = rotate low 7 lxor rotate low 18 lxor (low lsr 3) and s1 = rotate high 17 lxor rotate high 19 lxor (high lsr 10) in
      words.(i) <- (words.(i - 16) + s0 + words.(i - 7) + s1) land mask
    done;
    let v = Array.copy state in
    for i = 0 to 63 do
      let e = v.(4) and a = v.(0) in
      let t1 =
        (v.(7) + (rotate e 6 lxor rotate e 11 lxor rotate e 25) + ((e land v.(5)) lxor (lnot e land mask land v.(6))) + rounds.(i) + words.(i))
        land mask
      in
      let t2 = ((rotate a 2 lxor rotate a 13 lxor rotate a 22) + ((a land v.(1)) lxor (a land v.(2)) lxor (v.(1) land v.(2)))) land mask in
      v.(7) <- v.(6);
      v.(6) <- v.(5);
      v.(5) <- v.(4);
      v.(4) <- (v.(3) + t1) land mask;
      v.(3) <- v.(2);
      v.(2) <- v.(1);
      v.(1) <- v.(0);
      v.(0) <- (t1 + t2) land mask
    done;
    Array.iteri (fun i value -> state.(i) <- (state.(i) + value) land mask) v
  done;
  String.concat "" (Array.to_list (Array.map (Printf.sprintf "%08x") state))

let rec ensure_directory root relative =
  let full = Filename.concat root relative in
  if relative <> "." && relative <> "" && not (Sys.file_exists full) then (
    ensure_directory root (Filename.dirname relative);
    Unix.mkdir full 0o755)

let trash root path =
  let now = Unix.gettimeofday () in
  let t = Unix.localtime now in
  let stamp =
    Printf.sprintf "%04d%02d%02d-%02d%02d%02d-%03d" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
      (int_of_float (Float.rem now 1. *. 1000.))
  in
  let target = String.concat "/" [ ".teaide"; "trash"; stamp; path ] in
  match
    ignore (Unix.lstat (Filename.concat root path));
    ensure_directory root (Filename.dirname target);
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc ] 0o644 (Filename.concat root ".teaide/trash/.gitignore") (fun channel ->
        Out_channel.output_string channel "*\n");
    Unix.rename (Filename.concat root path) (Filename.concat root target)
  with
  | exception Sys_error reason -> Error ("Не удалось убрать в корзину " ^ path ^ ": " ^ reason)
  | exception Unix.Unix_error (error, _, _) -> Error ("Не удалось убрать в корзину " ^ path ^ ": " ^ Unix.error_message error)
  | () -> Ok target

let walk root =
  let rec go relative depth acc =
    let full = if relative = "" then root else Filename.concat root relative in
    match Sys.readdir full with
    | exception Sys_error _ -> acc
    | names ->
        Array.sort compare names;
        Array.fold_left
          (fun acc name ->
            if List.mem name skipped || String.length name = 0 || (name.[0] = '.' && name <> ".gitignore") then acc
            else
              let path = if relative = "" then name else Filename.concat relative name in
              if Sys.is_directory (Filename.concat root path) then go path (depth + 1) ((path, `Directory, depth) :: acc)
              else (path, `File, depth) :: acc)
          acc names
  in
  List.rev (go "" 0 [])

let language path =
  match Filename.extension path with
  | ".ml" | ".mli" -> "ocaml"
  | ".elm" -> "elm"
  | ".js" | ".mjs" -> "javascript"
  | ".ts" -> "typescript"
  | ".md" -> "markdown"
  | ".json" -> "json"
  | ".css" | ".scss" -> "css"
  | ".html" -> "html"
  | ".py" -> "python"
  | ".sh" -> "shell"
  | _ -> "text"

let tools root =
  let read path = In_channel.with_open_bin (Filename.concat root path) In_channel.input_all in
  let files () = List.filter_map (fun (path, kind, _) -> if kind = `File then Some path else None) (walk root) in
  let current path = match read path with exception Sys_error _ -> None | text -> Some text in
  let write path text =
    let full = Filename.concat root path in
    let temporary = Filename.concat (Filename.dirname full) (Printf.sprintf ".%s.teaide-%d" (Filename.basename full) (Unix.getpid ())) in
    match
      Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel text);
      Option.iter (Unix.chmod temporary) (match Unix.stat full with exception Unix.Unix_error _ -> None | stat -> Some stat.st_perm);
      Unix.rename temporary full
    with
    | exception Sys_error reason -> Error ("Не удалось записать " ^ path ^ ": " ^ reason)
    | exception Unix.Unix_error (error, _, _) ->
        (try Sys.remove temporary with Sys_error _ -> ());
        Error ("Не удалось записать " ^ path ^ ": " ^ Unix.error_message error)
    | () -> Ok (sha256 text)
  in
  let needed_path arguments key = Result.bind (Tool.needed arguments key) editable in
  let pattern arguments =
    Result.bind (Tool.needed arguments "pattern") (fun pattern ->
        if pattern = "" then Error "Пустой шаблон"
        else if String.contains pattern '\n' then Error "Шаблон должен быть в одной строке"
        else Ok pattern)
  in
  let substitute ~pattern ~replacement text =
    let n = String.length pattern and buffer = Buffer.create (String.length text) in
    let rec matches_at i j = j = n || (text.[i + j] = pattern.[j] && matches_at i (j + 1)) in
    let rec go i count =
      if i > String.length text - n then (
        Buffer.add_substring buffer text i (String.length text - i);
        count)
      else if matches_at i 0 then (
        Buffer.add_string buffer replacement;
        go (i + n) (count + 1))
      else (
        Buffer.add_char buffer text.[i];
        go (i + 1) count)
    in
    let count = go 0 0 in
    (Buffer.contents buffer, count)
  in
  let replacing arguments act =
    Result.bind (pattern arguments) (fun pattern ->
        Result.bind (paths arguments) (fun scope ->
            let chosen path = scope = [] || List.exists (fun prefix -> path = prefix || String.starts_with ~prefix:(prefix ^ "/") path) scope in
            Ok
              (act ~pattern
                 ~replacement:(Option.value ~default:"" (Tool.text arguments "replacement"))
                 (List.filter_map
                    (fun path ->
                      Option.bind (if chosen path then current path else None) (fun text ->
                          if String.contains text '\000' then None else Some (path, text)))
                    (files ())))))
  in
  [
    {
      Tool.name = "directory_tree";
      about = "Все файлы и папки проекта по порядку, с глубиной.";
      access = Tool.Reads;
      fields = [];
      run =
        (fun _ ->
          Ok
            (`Assoc
               [
                 ( "entries",
                   `List
                     (List.map
                        (fun (path, kind, depth) ->
                          `Assoc
                            [
                              ("path", `String path);
                              ("name", `String (Filename.basename path));
                              ("kind", `String (match kind with `File -> "file" | `Directory -> "directory"));
                              ("depth", `Int depth);
                            ])
                        (walk root)) );
               ]));
    };
    {
      name = "read_file";
      about = "Текст файла проекта.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (Result.bind (Tool.needed arguments "path") inside) (fun path ->
              match read path with
              | exception Sys_error reason -> Error reason
              | text ->
                  Ok (`Assoc [ ("path", `String path); ("language", `String (language path)); ("text", `String text) ])));
    };
    {
      name = "search_files";
      about = "Файлы, в имени которых по порядку есть буквы запроса.";
      access = Tool.Reads;
      fields = [ Tool.required "query" `String "Буквы имени" ];
      run =
        (fun arguments ->
          let query = String.lowercase_ascii (Option.value ~default:"" (Tool.text arguments "query")) in
          let matches path =
            let path = String.lowercase_ascii path in
            let rec go i j = i = String.length query || (j < String.length path && go (if query.[i] = path.[j] then i + 1 else i) (j + 1)) in
            go 0 0
          in
          Ok (`Assoc [ ("paths", `List (List.filteri (fun i _ -> i < 50) (List.filter matches (files ())) |> List.map (fun p -> `String p))) ]));
    };
    {
      name = "grep";
      about = "Строки файлов проекта, в которых есть текст.";
      access = Tool.Reads;
      fields = [ Tool.required "pattern" `String "Искомый текст" ];
      run =
        (fun arguments ->
          Result.map
            (fun pattern ->
              let contains line =
                let n = String.length pattern in
                let rec at i = i + n <= String.length line && (String.sub line i n = pattern || at (i + 1)) in
                n > 0 && at 0
              in
              let hits =
                List.concat_map
                  (fun path ->
                    match read path with
                    | exception Sys_error _ -> []
                    | text ->
                        List.concat
                          (List.mapi
                             (fun index line ->
                               if contains line then
                                 [ `Assoc [ ("path", `String path); ("line", `Int (index + 1)); ("text", `String (String.trim line)) ] ]
                               else [])
                             (String.split_on_char '\n' text)))
                  (files ())
              in
              `Assoc [ ("matches", `List (List.filteri (fun i _ -> i < 200) hits)) ])
            (Tool.needed arguments "pattern"));
    };
    {
      name = "write_file";
      about = "Записать текст в файл проекта целиком; base — sha256 текста, с которого начинали, чтобы не затереть чужие правки.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "path" `String "Путь от корня проекта";
          Tool.required "text" `String "Новый текст файла";
          Tool.optional "base" `String "sha256 (hex) текста, с которого начиналась правка";
        ];
      run =
        (fun arguments ->
          Result.bind (needed_path arguments "path") (fun path ->
              Result.bind (Tool.needed arguments "text") (fun text ->
                  let saved () = Result.map (fun version -> `Assoc [ ("path", `String path); ("version", `String version) ]) (write path text) in
                  match (Tool.text arguments "base", Option.map sha256 (current path)) with
                  | None, _ -> saved ()
                  | Some base, Some version when version = base -> saved ()
                  | Some _, Some version -> Error ("Конфликт: файл " ^ path ^ " изменился после начала правки (текущая версия " ^ version ^ ")")
                  | Some _, None -> Error ("Конфликт: файла " ^ path ^ " больше нет"))));
    };
    {
      name = "create_file";
      about = "Создать новый файл; уже существующий не трогает.";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Путь от корня проекта"; Tool.optional "text" `String "Начальный текст, по умолчанию пусто" ];
      run =
        (fun arguments ->
          Result.bind (needed_path arguments "path") (fun path ->
              let text = Option.value ~default:"" (Tool.text arguments "text") in
              match
                ensure_directory root (Filename.dirname path);
                Unix.openfile (Filename.concat root path) [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_EXCL; Unix.O_CLOEXEC ] 0o644
              with
              | exception Unix.Unix_error (Unix.EEXIST, _, _) -> Error ("Уже существует: " ^ path)
              | exception Unix.Unix_error (error, _, _) -> Error ("Не удалось создать " ^ path ^ ": " ^ Unix.error_message error)
              | descriptor ->
                  let channel = Unix.out_channel_of_descr descriptor in
                  Out_channel.output_string channel text;
                  Out_channel.close channel;
                  Ok (`Assoc [ ("path", `String path); ("version", `String (sha256 text)) ])));
    };
    {
      name = "create_directory";
      about = "Создать папку вместе с недостающими родительскими.";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (needed_path arguments "path") (fun path ->
              match ensure_directory root path with
              | exception Unix.Unix_error (error, _, _) -> Error ("Не удалось создать папку " ^ path ^ ": " ^ Unix.error_message error)
              | () when Sys.is_directory (Filename.concat root path) -> Ok (`Assoc [ ("path", `String path) ])
              | () -> Error ("Это файл, а не папка: " ^ path)));
    };
    {
      name = "rename_path";
      about = "Переименовать или переместить файл или папку внутри проекта.";
      access = Tool.Changes;
      fields = [ Tool.required "from" `String "Что переименовать"; Tool.required "to" `String "Новый путь" ];
      run =
        (fun arguments ->
          Result.bind (needed_path arguments "from") (fun source ->
              Result.bind (needed_path arguments "to") (fun target ->
                  match Unix.lstat (Filename.concat root target) with
                  | _ -> Error ("Уже существует: " ^ target)
                  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> (
                      match
                        ensure_directory root (Filename.dirname target);
                        Unix.rename (Filename.concat root source) (Filename.concat root target)
                      with
                      | exception Unix.Unix_error (error, _, _) ->
                          Error ("Не удалось переименовать " ^ source ^ ": " ^ Unix.error_message error)
                      | () -> Ok (`Assoc [ ("from", `String source); ("to", `String target) ]))
                  | exception Unix.Unix_error (error, _, _) -> Error (target ^ ": " ^ Unix.error_message error))));
    };
    {
      name = "delete_path";
      about = "Убрать файл или папку в корзину .teaide/trash (не удаляет насовсем).";
      access = Tool.Changes;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (needed_path arguments "path") (fun path ->
              Result.map (fun target -> `Assoc [ ("path", `String path); ("trash", `String target) ]) (trash root path)));
    };
    {
      name = "find_replace";
      about = "Показать, что изменит замена текста в файлах проекта, ничего не меняя.";
      access = Tool.Reads;
      fields =
        [
          Tool.required "pattern" `String "Искомый текст (одна строка, без регулярных выражений)";
          Tool.required "replacement" `String "Чем заменить";
          Tool.optional "paths" `String "Файлы или папки для поиска: JSON-массив строк или пути через перевод строки; по умолчанию весь проект";
        ];
      run =
        (fun arguments ->
          replacing arguments (fun ~pattern ~replacement chosen ->
              let hits =
                List.concat_map
                  (fun (path, text) ->
                    List.concat
                      (List.mapi
                         (fun index line ->
                           match substitute ~pattern ~replacement line with
                           | _, 0 -> []
                           | after, count ->
                               [ (path, count, `Assoc [ ("path", `String path); ("line", `Int (index + 1)); ("before", `String line); ("after", `String after) ]) ])
                         (String.split_on_char '\n' text)))
                  chosen
              in
              `Assoc
                [
                  ("hits", `List (List.filteri (fun i _ -> i < 500) (List.map (fun (_, _, hit) -> hit) hits)));
                  ("count", `Int (List.fold_left (fun total (_, count, _) -> total + count) 0 hits));
                  ("files", `Int (List.length (List.sort_uniq compare (List.map (fun (path, _, _) -> path) hits))));
                ]));
    };
    {
      name = "apply_replace";
      about = "Заменить текст во всех подходящих файлах проекта.";
      access = Tool.Changes;
      fields =
        [
          Tool.required "pattern" `String "Искомый текст (одна строка, без регулярных выражений)";
          Tool.required "replacement" `String "Чем заменить";
          Tool.optional "paths" `String "Файлы или папки: JSON-массив строк или пути через перевод строки; по умолчанию весь проект";
        ];
      run =
        (fun arguments ->
          Result.join
            (replacing arguments (fun ~pattern ~replacement chosen ->
                 Result.map
                   (fun changed ->
                     `Assoc
                       [
                         ("files", `List (List.map (fun (path, count, version) -> `Assoc [ ("path", `String path); ("count", `Int count); ("version", `String version) ]) changed));
                         ("count", `Int (List.fold_left (fun total (_, count, _) -> total + count) 0 changed));
                       ])
                   (List.fold_right
                      (fun (path, text) rest ->
                        Result.bind rest (fun rest ->
                            match substitute ~pattern ~replacement text with
                            | _, 0 -> Ok rest
                            | after, count -> Result.map (fun version -> (path, count, version) :: rest) (write path after)))
                      chosen (Ok [])))));
    };
    {
      name = "file_info";
      about = "Размер, число строк, язык, время изменения и версия (sha256) файла.";
      access = Tool.Reads;
      fields = [ Tool.required "path" `String "Путь от корня проекта" ];
      run =
        (fun arguments ->
          Result.bind (Result.bind (Tool.needed arguments "path") inside) (fun path ->
              match (Unix.stat (Filename.concat root path), read path) with
              | exception Unix.Unix_error (error, _, _) -> Error (path ^ ": " ^ Unix.error_message error)
              | exception Sys_error reason -> Error reason
              | stat, text ->
                  let t = Unix.gmtime stat.st_mtime in
                  let breaks = List.length (String.split_on_char '\n' text) - 1 in
                  Ok
                    (`Assoc
                       [
                         ("path", `String path);
                         ("size", `Int stat.st_size);
                         ("lines", `Int (if text = "" || String.ends_with ~suffix:"\n" text then breaks else breaks + 1));
                         ("language", `String (language path));
                         ( "modified",
                           `String
                             (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec) );
                         ("version", `String (sha256 text));
                       ])));
    };
  ]
