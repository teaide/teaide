let tools { World.Notion.pages; databases; discussions } =
  let url id = "https://app.notion.com/p/" ^ id in
  let now () =
    let t = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02d.000Z" (t.tm_year + 1900) (t.tm_mon + 1) t.tm_mday t.tm_hour t.tm_min t.tm_sec
  in
  let dashed id =
    if String.length id = 32 then
      String.concat "-" [ String.sub id 0 8; String.sub id 8 4; String.sub id 12 4; String.sub id 16 4; String.sub id 20 12 ]
    else id
  in
  let key raw =
    let bare = Str.global_replace (Str.regexp_string "{{") "" (Str.global_replace (Str.regexp_string "}}") "" (String.trim raw)) in
    let bare = List.hd (String.split_on_char '?' bare) in
    if String.starts_with ~prefix:"collection://" bare then bare
    else Str.global_replace (Str.regexp_string "-") "" (List.nth (List.rev (String.split_on_char '/' bare)) 0)
  in
  let escaped text =
    List.fold_left (fun text (from, into) -> Str.global_replace (Str.regexp_string from) into text) text [ ("&", "&amp;"); ("<", "&lt;"); (">", "&gt;"); ("\"", "&quot;") ]
  in
  let contains text word =
    let text = String.lowercase_ascii text and word = String.lowercase_ascii word in
    let n = String.length word in
    let rec at i = i + n <= String.length text && (String.sub text i n = word || at (i + 1)) in
    n = 0 || at 0
  in
  let replaced ~all text old next =
    let pattern = Str.regexp_string old and template = Str.global_replace (Str.regexp_string "\\") "\\\\\\\\" next in
    match Str.search_forward pattern text 0 with
    | exception Not_found -> None
    | _ -> Some (match all with `All -> Str.global_replace pattern template text | `First -> Str.replace_first pattern template text)
  in
  let database_by id = List.find_opt (fun (database : World.Notion.database) -> database.id = id || "collection://" ^ database.source = id) databases in
  let page_title = Hashtbl.create 16 in
  List.iter (fun (page : World.Notion.page) -> Hashtbl.replace page_title page.id page.title) pages;
  let markdown blocks =
    String.concat "\n"
      (List.map
         (function
           | World.Notion.Heading text -> "## " ^ text
           | Paragraph text -> text
           | Bullet text -> "- " ^ text
           | Todo (`Checked, text) -> "- [x] " ^ text
           | Todo (`Unchecked, text) -> "- [ ] " ^ text
           | Quote text -> "> " ^ text
           | Callout text -> "<callout icon=\"💡\">\n" ^ text ^ "\n</callout>"
           | Code text -> "```\n" ^ text ^ "\n```"
           | Table rows ->
               let row cells = "| " ^ String.concat " | " cells ^ " |" in
               String.concat "\n"
                 (match rows with
                 | header :: rest -> row header :: row (List.map (fun _ -> "---") header) :: List.map row rest
                 | [] -> [])
           | Subpage id -> Printf.sprintf "<page url=\"%s\">%s</page>" (url id) (escaped (Option.value ~default:"" (Hashtbl.find_opt page_title id)))
           | Database id ->
               Option.fold ~none:""
                 ~some:(fun (database : World.Notion.database) ->
                   Printf.sprintf "<database url=\"%s\" data-source-url=\"collection://%s\" inline=\"true\">%s</database>" (url database.id) database.source
                     (escaped database.title))
                 (database_by id))
         blocks)
  in
  let pages = ref (List.map (fun (page : World.Notion.page) -> (page, markdown page.blocks)) pages) in
  let discussions = ref discussions in
  let found raw =
    let id = key raw in
    Option.to_result ~none:(Tool.unknown "page" (`String raw)) (List.find_opt (fun ((page : World.Notion.page), _) -> page.id = id) !pages)
  in
  let changed (page : World.Notion.page) body =
    pages := List.map (fun (((other : World.Notion.page), _) as kept) -> if other.id = page.id then (page, body) else kept) !pages
  in
  let schema (database : World.Notion.database) =
    let option color name = `Assoc [ ("name", `String name); ("color", `String color) ] in
    `Assoc
      (List.map
         (fun (name, kind) ->
           ( name,
             `Assoc
               (("name", `String name)
               ::
               (match kind with
               | World.Notion.Title -> [ ("type", `String "title") ]
               | Status { to_do; in_progress; complete } ->
                   [
                     ("type", `String "status");
                     ( "groups",
                       `Assoc
                         [
                           ("to_do", `List (List.map (option "default") to_do));
                           ("in_progress", `List (List.map (option "blue") in_progress));
                           ("complete", `List (List.map (option "green") complete));
                         ] );
                   ]
               | Select names -> [ ("type", `String "select"); ("options", `List (List.map (option "gray") names)) ]
               | Date -> [ ("type", `String "date") ]
               | Text -> [ ("type", `String "text") ])) ))
         database.columns)
  in
  let title_column (database : World.Notion.database) =
    Option.value ~default:"Name" (List.find_map (fun (name, kind) -> match kind with World.Notion.Title -> Some name | _ -> None) database.columns)
  in
  let ancestors parent =
    let rec up parent depth =
      let line kind id title =
        Printf.sprintf "<%s url=\"%s\" title=\"%s\"/>" (if depth = 1 then "parent-" ^ kind else Printf.sprintf "ancestor-%d-%s" depth kind) (url id) (escaped title)
      in
      match parent with
      | World.Notion.Workspace -> []
      | Under id ->
          Option.fold ~none:[]
            ~some:(fun ((page : World.Notion.page), _) -> line "page" page.id page.title :: up page.parent (depth + 1))
            (List.find_opt (fun ((page : World.Notion.page), _) -> page.id = id) !pages)
      | Row id ->
          Option.fold ~none:[]
            ~some:(fun (database : World.Notion.database) -> line "database" database.id database.title :: up (Under database.parent) (depth + 1))
            (database_by id)
    in
    match up parent 1 with [] -> "<ancestor-path></ancestor-path>" | lines -> String.concat "\n" (("<ancestor-path>" :: lines) @ [ "</ancestor-path>" ])
  in
  let row ((page : World.Notion.page), _) (database : World.Notion.database) =
    `Assoc
      ([ ("url", `String (url page.id)); ("createdTime", `String page.edited) ]
      @ List.concat_map
          (fun (name, kind) ->
            match kind with
            | World.Notion.Title -> [ (name, `String page.title) ]
            | Date ->
                let start = "date:" ^ name ^ ":start" in
                Option.fold ~none:[] ~some:(fun day -> [ (start, `String day); ("date:" ^ name ^ ":is_datetime", `Int 0) ]) (List.assoc_opt start page.properties)
            | Status _ | Select _ | Text -> Option.fold ~none:[] ~some:(fun value -> [ (name, `String value) ]) (List.assoc_opt name page.properties))
          database.columns)
  in
  let rows (database : World.Notion.database) = List.filter (fun ((page : World.Notion.page), _) -> page.parent = World.Notion.Row database.id) !pages in
  let data_source (database : World.Notion.database) =
    let names = List.map fst database.columns in
    let view kind name =
      Yojson.Safe.to_string
        (`Assoc
           [
             ("dataSourceUrl", `String ("{{collection://" ^ database.source ^ "}}"));
             ("displayProperties", `List (List.map (fun name -> `String name) names));
             ("name", `String name);
             ("type", `String kind);
           ])
    in
    String.concat "\n"
      [
        Printf.sprintf "<data-source url=\"{{collection://%s}}\">" database.source;
        "The title of this Data Source is: " ^ database.title;
        "";
        "Here is the database's configurable state:";
        "<data-source-state>";
        Yojson.Safe.to_string
          (`Assoc [ ("name", `String database.title); ("schema", schema database); ("url", `String ("collection://" ^ database.source)) ]);
        "</data-source-state>";
        "</data-source>";
        "</data-sources>";
        "Here are the Database's Views:";
        "<views>";
        Printf.sprintf "<view url=\"{{view://%s-0001}}\">" database.source;
        view "table" "All tasks";
        "</view>";
        Printf.sprintf "<view url=\"{{view://%s-0002}}\">" database.source;
        view "board" "Board";
        "</view>";
        "</views>";
      ]
  in
  let fetched_database (database : World.Notion.database) =
    `Assoc
      [
        ("metadata", `Assoc [ ("type", `String "database") ]);
        ("title", `String database.title);
        ("url", `String (url database.id));
        ( "text",
          `String
            (String.concat "\n"
               [
                 Printf.sprintf "<database url=\"{{%s}}\" inline=\"true\">" (url database.id);
                 "The title of this Database is: " ^ database.title;
                 ancestors (World.Notion.Under database.parent);
                 "Here are the Database's Data Sources:";
                 "<data-sources>";
                 data_source database;
                 "</database>";
               ]) );
      ]
  in
  let fetched_page ((page : World.Notion.page), body) =
    let properties =
      match page.parent with
      | World.Notion.Row id ->
          Option.fold ~none:(`Assoc [ ("title", `String page.title) ])
            ~some:(fun database -> match row (page, body) database with `Assoc fields -> `Assoc (List.remove_assoc "url" (List.remove_assoc "createdTime" fields)) | other -> other)
            (database_by id)
      | Workspace | Under _ -> `Assoc [ ("title", `String page.title) ]
    in
    `Assoc
      [
        ("metadata", `Assoc [ ("type", `String "page") ]);
        ("title", `String page.title);
        ("url", `String (url page.id));
        ( "text",
          `String
            (String.concat "\n"
               [
                 Printf.sprintf "Here is the result of \"fetch\" for the Page with URL %s as of %s:" (url page.id) page.edited;
                 Printf.sprintf "<page url=\"%s\" icon=\"%s\">" (url page.id) page.icon;
                 ancestors page.parent;
                 "<properties>";
                 Yojson.Safe.to_string properties;
                 "</properties>";
                 "<content>";
                 body;
                 "</content>";
                 "</page>";
               ]) );
        ("page_last_edited_at", `String page.edited);
      ]
  in
  let created ~parent (spec : Yojson.Safe.t) =
    let open Yojson.Safe.Util in
    let properties = match member "properties" spec with `Assoc fields -> fields | _ -> [] in
    let text field = match field with `String value -> Some value | `Int n -> Some (string_of_int n) | `Float f -> Some (string_of_float f) | _ -> None in
    let title_key = match parent with World.Notion.Row id -> Option.fold ~none:"title" ~some:title_column (database_by id) | Workspace | Under _ -> "title" in
    let title = Option.value ~default:"Untitled" (Option.bind (List.assoc_opt title_key properties) text) in
    let id = String.concat "" (List.init 4 (fun part -> Printf.sprintf "%08x" (Hashtbl.hash (part, title, now (), List.length !pages) land 0xffffffff))) in
    let page =
      {
        World.Notion.id;
        title;
        icon = Option.value ~default:"" (to_string_option (member "icon" spec));
        parent;
        author = "You";
        edited = now ();
        properties = List.filter_map (fun (name, value) -> if name = title_key then None else Option.map (fun value -> (name, value)) (text value)) properties;
        blocks = [];
      }
    in
    Hashtbl.replace page_title id title;
    pages := !pages @ [ (page, Option.value ~default:"" (to_string_option (member "content" spec))) ];
    (match parent with
    | Under above ->
        Result.iter
          (fun ((holder : World.Notion.page), body) -> changed holder (body ^ Printf.sprintf "\n<page url=\"%s\">%s</page>" (url id) (escaped title)))
          (found above)
    | Workspace | Row _ -> ());
    `Assoc [ ("id", `String (dashed id)); ("url", `String (url id)); ("properties", `Assoc properties) ]
  in
  let discussion_url (discussion : World.Notion.discussion) = Printf.sprintf "discussion://%s/%s/%s" discussion.page discussion.page discussion.id in
  let discussion_by raw =
    let id = List.nth (List.rev (String.split_on_char '/' raw)) 0 in
    Option.to_result ~none:(Tool.unknown "discussion" (`String raw)) (List.find_opt (fun (discussion : World.Notion.discussion) -> discussion.id = id) !discussions)
  in
  [
    {
      By_fields.name = "notion-search";
      about = "Search Notion pages and databases by title and content.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "query" `String "Short, specific keywords";
          By_fields.optional "query_type" (`Choice [ "internal"; "user" ]) "internal or user";
          By_fields.optional "page_size" `Integer "Maximum number of results (default 10)";
          By_fields.optional "page_url" `String "Restrict the search to a page and its descendants";
        ];
      run =
        (fun arguments ->
          let query = Option.value ~default:"" (By_fields.text arguments "query") in
          let size = By_fields.number arguments "page_size" ~default:10 in
          let highlight body =
            let plain line = String.trim (Str.global_replace (Str.regexp "<[^>]*>") "" line) in
            let lines = List.filter (fun line -> line <> "" && contains line query) (List.map plain (String.split_on_char '\n' body)) in
            Option.value ~default:"" (List.nth_opt lines 0)
          in
          let within =
            Option.map
              (fun raw ->
                let root = key raw in
                let rec inside (page : World.Notion.page) =
                  page.id = root
                  ||
                  match page.parent with
                  | World.Notion.Workspace -> false
                  | Under id -> Result.fold ~error:(fun _ -> false) ~ok:(fun (above, _) -> inside above) (found id)
                  | Row id -> Option.fold ~none:false ~some:(fun (database : World.Notion.database) -> Result.fold ~error:(fun _ -> false) ~ok:(fun (above, _) -> inside above) (found database.parent)) (database_by id)
                in
                inside)
              (By_fields.text arguments "page_url")
          in
          let hits =
            List.filter_map
              (fun (((page : World.Notion.page), body) as entry) ->
                if (contains page.title query || contains body query) && Option.fold ~none:true ~some:(fun inside -> inside page) within then
                  Some
                    ( page.edited,
                      `Assoc
                        [
                          ("id", `String (dashed page.id));
                          ("title", `String page.title);
                          ("url", `String (url page.id));
                          ("type", `String "page");
                          ("highlight", `String (highlight (snd entry)));
                          ("timestamp", `String page.edited);
                        ] )
                else None)
              !pages
            @ List.filter_map
                (fun (database : World.Notion.database) ->
                  if contains database.title query && within = None then
                    Some
                      ( "",
                        `Assoc
                          [
                            ("id", `String (dashed database.id));
                            ("title", `String database.title);
                            ("url", `String (url database.id));
                            ("type", `String "database");
                            ("highlight", `String "");
                            ("timestamp", `String "");
                          ] )
                  else None)
                databases
          in
          Ok
            (`Assoc
               [
                 ("results", `List (List.filteri (fun i _ -> i < size) (List.map snd (List.stable_sort (fun (a, _) (b, _) -> compare b a) hits))));
                 ("type", `String "workspace_search");
               ]));
    };
    {
      name = "notion-list-recent-pages";
      about = "Pages and databases the user recently viewed, most recent first.";
      access = Tool.Reads;
      fields = [ By_fields.optional "limit" `Integer "Maximum results to return (1-200)" ];
      run =
        (fun arguments ->
          let entry kind id title icon = `Assoc [ ("type", `String kind); ("url", `String (url id ^ "?pvs=204")); ("title", `String title); ("icon", `String icon) ] in
          let recent =
            List.filter_map
              (fun ((page : World.Notion.page), _) ->
                match page.parent with Row _ -> None | Workspace | Under _ -> Some (page.edited, entry "page" page.id page.title page.icon))
              !pages
            @ List.map (fun (database : World.Notion.database) -> ("", entry "database" database.id database.title "")) databases
          in
          let limit = By_fields.number arguments "limit" ~default:50 in
          Ok (`Assoc [ ("results", `List (List.filteri (fun i _ -> i < limit) (List.map snd (List.stable_sort (fun (a, _) (b, _) -> compare b a) recent)))) ]));
    };
    {
      name = "notion-fetch";
      about = "A page as Notion-flavored Markdown, or a database or data source with its schema, by URL or ID.";
      access = Tool.Reads;
      fields = [ By_fields.required "id" `String "The ID or URL of the page, database or data source (collection://…)" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "id") (fun raw ->
              match database_by (key raw) with
              | Some database -> Ok (fetched_database database)
              | None -> Result.map fetched_page (found raw)));
    };
    {
      name = "notion-query-data-sources";
      about = "Rows of a data source: data.mode \"rows\" with data_source_url and an optional filter, or SQL SELECT * FROM \"collection://…\".";
      access = Tool.Reads;
      fields = [ By_fields.required "data" `Object "{mode, data_source_url, filter, limit} or {data_source_urls, query}" ];
      run =
        (fun arguments ->
          let open Yojson.Safe.Util in
          let data = member "data" arguments in
          let source =
            match (to_string_option (member "mode" data), to_string_option (member "query" data)) with
            | Some "rows", _ -> Option.to_result ~none:{ Tool.code = "missing_argument"; id = `String "data_source_url"; text = "Missing data.data_source_url" } (to_string_option (member "data_source_url" data))
            | (Some "sql" | None), Some query -> (
                match Str.string_match (Str.regexp_case_fold "^ *select +\\* +from +[\"\\[]\\([^]\"]*\\)[]\"] *\\(limit +[0-9]+ *\\)?;? *$") query 0 with
                | true -> Ok (Str.matched_group 1 query)
                | false -> Error { Tool.code = "unsupported_query"; id = `String query; text = "The demo data sources only answer SELECT * FROM \"collection://…\"" })
            | Some other, _ -> Error { Tool.code = "unsupported_mode"; id = `String other; text = "The demo data sources answer the rows and sql modes" }
            | None, None -> Error { Tool.code = "missing_argument"; id = `String "data.query"; text = "Missing data.query" }
          in
          Result.bind source (fun source ->
              Result.bind (Option.to_result ~none:(Tool.unknown "data_source" (`String source)) (database_by (key source))) (fun database ->
                  let filters = match member "filter" data with `Assoc _ as filter -> (match member "filters" filter with `List filters -> filters | _ -> []) | _ -> [] in
                  let kept =
                    List.fold_left
                      (fun kept filter ->
                        Result.bind kept (fun kept ->
                            let property = Option.value ~default:"" (to_string_option (member "property" filter)) in
                            let wanted = Option.value ~default:"" (to_string_option (member "value" (member "value" filter))) in
                            let value entry = Option.value ~default:"" (match row entry database with `Assoc fields -> Option.bind (List.assoc_opt property fields) to_string_option | _ -> None) in
                            match to_string_option (member "operator" filter) with
                            | Some ("status_is" | "enum_is" | "string_is") -> Ok (List.filter (fun entry -> value entry = wanted) kept)
                            | Some ("status_is_not" | "enum_is_not" | "string_is_not") -> Ok (List.filter (fun entry -> value entry <> wanted) kept)
                            | Some "string_contains" -> Ok (List.filter (fun entry -> contains (value entry) wanted) kept)
                            | other -> Error { Tool.code = "unsupported_filter"; id = `String (Option.value ~default:"" other); text = "The demo data sources filter by is, is not and contains" }))
                      (Ok (rows database)) filters
                  in
                  let limit = Option.value ~default:100 (to_int_option (member "limit" data)) in
                  Result.map
                    (fun kept -> `Assoc [ ("results", `List (List.filteri (fun i _ -> i < limit) (List.map (fun entry -> row entry database) kept))); ("has_more", `Bool false) ])
                    kept)));
    };
    {
      name = "notion-create-pages";
      about = "Create pages under a page or in a data source, with properties and Notion-flavored Markdown content.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "pages" `Objects "The pages: {properties: {title: …}, content, icon}";
          By_fields.optional "parent" `Object "{page_id}, {database_id} or {data_source_id}; private at the workspace level when omitted";
        ];
      run =
        (fun arguments ->
          let open Yojson.Safe.Util in
          let parent = member "parent" arguments in
          let parent =
            match (to_string_option (member "page_id" parent), to_string_option (member "data_source_id" parent), to_string_option (member "database_id" parent)) with
            | Some page, _, _ -> Result.map (fun ((page : World.Notion.page), _) -> World.Notion.Under page.id) (found page)
            | None, Some source, _ ->
                let source = if String.starts_with ~prefix:"collection://" source then source else "collection://" ^ source in
                Option.to_result ~none:(Tool.unknown "data_source" (`String source)) (Option.map (fun (database : World.Notion.database) -> World.Notion.Row database.id) (database_by source))
            | None, None, Some id -> Option.to_result ~none:(Tool.unknown "database" (`String id)) (Option.map (fun (database : World.Notion.database) -> World.Notion.Row database.id) (database_by (key id)))
            | None, None, None -> Ok World.Notion.Workspace
          in
          Result.bind parent (fun parent ->
              match member "pages" arguments with
              | `List (_ :: _ as specs) -> Ok (`Assoc [ ("pages", `List (List.map (created ~parent) specs)) ])
              | _ -> Error { Tool.code = "missing_argument"; id = `String "pages"; text = "Missing argument pages" }));
    };
    {
      name = "notion-update-page";
      about = "Update a page's properties or content: update_properties, update_content (search and replace), replace_content or insert_content.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "page_id" `String "The page ID or URL";
          By_fields.required "command" (`Choice [ "update_properties"; "update_content"; "replace_content"; "insert_content" ]) "The update command";
          By_fields.optional "properties" `Object "For update_properties: property names to values, title for a page outside a database";
          By_fields.optional "content_updates" `Objects "For update_content: [{old_str, new_str, replace_all_matches}]";
          By_fields.optional "new_str" `String "For replace_content: the whole new content";
          By_fields.optional "content" `String "For insert_content: the Markdown to insert";
          By_fields.optional "position" `Object "For insert_content: {type: start} or {type: end}";
        ];
      run =
        (fun arguments ->
          let open Yojson.Safe.Util in
          Result.bind (By_fields.given arguments "page_id") (fun raw ->
              Result.bind (found raw) (fun ((page : World.Notion.page), body) ->
                  let touched = { page with edited = now () } in
                  let answer warnings = `Assoc ([ ("page_id", `String (dashed page.id)) ] @ match warnings with [] -> [] | some -> [ ("warnings", `List (List.map (fun w -> `String w) some)) ]) in
                  match By_fields.text arguments "command" with
                  | Some "update_properties" ->
                      let title_key = match page.parent with World.Notion.Row id -> Option.fold ~none:"title" ~some:title_column (database_by id) | Workspace | Under _ -> "title" in
                      let fields = match member "properties" arguments with `Assoc fields -> fields | _ -> [] in
                      let title = Option.value ~default:page.title (Option.bind (List.assoc_opt title_key fields) to_string_option) in
                      let properties =
                        List.fold_left
                          (fun kept (name, value) ->
                            if name = title_key then kept
                            else match value with `String text -> (name, text) :: List.remove_assoc name kept | `Null -> List.remove_assoc name kept | _ -> kept)
                          page.properties fields
                      in
                      Hashtbl.replace page_title page.id title;
                      changed { touched with title; properties } body;
                      Ok (answer [])
                  | Some "update_content" ->
                      let updates = match member "content_updates" arguments with `List updates -> updates | _ -> [] in
                      let body', missed =
                        List.fold_left
                          (fun (text, missed) update ->
                            let old = Option.value ~default:"" (to_string_option (member "old_str" update)) and next = Option.value ~default:"" (to_string_option (member "new_str" update)) in
                            let all = match member "replace_all_matches" update with `Bool true -> `All | _ -> `First in
                            Option.fold ~none:(text, old :: missed) ~some:(fun text -> (text, missed)) (if old = "" then None else replaced ~all text old next))
                          (body, []) updates
                      in
                      if List.length missed = List.length updates then Error { Tool.code = "no_match"; id = `String (String.concat ", " missed); text = "No content update matched the page" }
                      else (
                        changed touched body';
                        Ok (answer (List.rev_map (fun old -> "No match for " ^ old) missed)))
                  | Some "replace_content" ->
                      Result.map
                        (fun next ->
                          changed touched next;
                          answer [])
                        (By_fields.given arguments "new_str")
                  | Some "insert_content" ->
                      Result.map
                        (fun content ->
                          let at_start = match to_string_option (member "type" (member "position" arguments)) with Some "start" -> true | _ -> false in
                          changed touched (if at_start then content ^ "\n" ^ body else if body = "" then content else body ^ "\n" ^ content);
                          answer [])
                        (By_fields.given arguments "content")
                  | Some other -> Error { Tool.code = "unsupported_command"; id = `String other; text = "The demo pages take update_properties, update_content, replace_content and insert_content" }
                  | None -> Error { Tool.code = "missing_argument"; id = `String "command"; text = "Missing argument command" })));
    };
    {
      name = "notion-get-comments";
      about = "Page-level and inline discussions of a page, as XML.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "page_id" `String "The page ID or URL";
          By_fields.optional "include_resolved" `Boolean "Include resolved discussions (default false)";
          By_fields.optional "discussion_id" `String "Only this discussion";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "page_id") (fun raw ->
              Result.map
                (fun ((page : World.Notion.page), _) ->
                  let resolved = By_fields.flag arguments "include_resolved" ~set:`Included ~unset:`Left_out in
                  let wanted = Option.map (fun raw -> List.nth (List.rev (String.split_on_char '/' raw)) 0) (By_fields.text arguments "discussion_id") in
                  let shown =
                    List.filter
                      (fun (discussion : World.Notion.discussion) ->
                        discussion.page = page.id
                        && (match (discussion.state, resolved) with `Open, _ | `Resolved, `Included -> true | `Resolved, `Left_out -> false)
                        && Option.fold ~none:true ~some:(fun id -> id = discussion.id) wanted)
                      !discussions
                  in
                  let total = List.length (List.filter (fun (discussion : World.Notion.discussion) -> discussion.page = page.id) !discussions) in
                  let xml =
                    String.concat "\n"
                      ((Printf.sprintf "<discussions total-count=\"%d\" shown-count=\"%d\">" total (List.length shown)
                       :: List.concat_map
                            (fun (discussion : World.Notion.discussion) ->
                              let count = List.length discussion.comments in
                              (Printf.sprintf "<discussion id=\"%s\" comment-count=\"%d\" total-comment-count=\"%d\" resolved=\"%s\">" (discussion_url discussion) count count
                                 (match discussion.state with `Open -> "false" | `Resolved -> "true")
                              :: (if discussion.anchor = "" then [] else [ "<context>" ^ escaped discussion.anchor ^ "</context>" ]))
                              @ List.mapi
                                  (fun i (comment : World.Notion.comment) ->
                                    Printf.sprintf "<comment id=\"%s-%d\" author=\"%s\" created=\"%s\"%s>%s</comment>" discussion.id (i + 1) (escaped comment.author) comment.created
                                      (if comment.author = "You" then " by-you=\"true\"" else "")
                                      (escaped comment.text))
                                  discussion.comments
                              @ [ "</discussion>" ])
                            shown)
                      @ [ "</discussions>" ])
                  in
                  `Assoc [ ("discussions", `String xml) ])
                (found raw)));
    };
    {
      name = "notion-create-comment";
      about = "Add a comment to a page, to a text on it (selection_with_ellipsis), or to an existing discussion.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "page_id" `String "The page ID or URL";
          By_fields.optional "markdown" `String "The comment as inline Markdown";
          By_fields.optional "discussion_id" `String "Reply to this discussion";
          By_fields.optional "selection_with_ellipsis" `String "About ten characters from each end of the text, joined by ...";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "page_id") (fun raw ->
              Result.bind (found raw) (fun ((page : World.Notion.page), body) ->
                  Result.bind (By_fields.given arguments "markdown") (fun text ->
                      let comment = { World.Notion.author = "You"; created = now (); text } in
                      match By_fields.text arguments "discussion_id" with
                      | Some wanted ->
                          Result.map
                            (fun (discussion : World.Notion.discussion) ->
                              let grown = { discussion with comments = discussion.comments @ [ comment ] } in
                              discussions := List.map (fun (other : World.Notion.discussion) -> if other.id = discussion.id then grown else other) !discussions;
                              `Assoc [ ("id", `String (Printf.sprintf "%s-%d" grown.id (List.length grown.comments))); ("discussion_id", `String (discussion_url grown)) ])
                            (discussion_by wanted)
                      | None ->
                          let anchor =
                            Option.fold ~none:(Ok "")
                              ~some:(fun selection ->
                                let start = List.hd (Str.split_delim (Str.regexp_string "...") selection) in
                                Option.to_result
                                  ~none:{ Tool.code = "no_match"; id = `String selection; text = "The selection is not on the page" }
                                  (List.find_opt (fun line -> start <> "" && contains line start) (String.split_on_char '\n' body)
                                  |> Option.map (fun line -> Str.global_replace (Str.regexp "^\\(- \\[[ x]\\] \\|- \\|## \\|> \\)") "" line)))
                              (By_fields.text arguments "selection_with_ellipsis")
                          in
                          Result.map
                            (fun anchor ->
                              let started = { World.Notion.id = Printf.sprintf "d%d" (List.length !discussions + 1); page = page.id; anchor; state = `Open; comments = [ comment ] } in
                              discussions := !discussions @ [ started ];
                              `Assoc [ ("id", `String (started.id ^ "-1")); ("discussion_id", `String (discussion_url started)) ])
                            anchor))));
    };
    {
      name = "notion-set-discussion-resolved";
      about = "Resolve or reopen a comment discussion.";
      access = Tool.Changes;
      fields = [ By_fields.required "discussion_id" `String "The discussion ID or URL"; By_fields.required "resolved" `Boolean "True to resolve, false to reopen" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "discussion_id") (fun raw ->
              Result.map
                (fun (discussion : World.Notion.discussion) ->
                  let state = By_fields.flag arguments "resolved" ~set:`Resolved ~unset:`Open in
                  discussions := List.map (fun (other : World.Notion.discussion) -> if other.id = discussion.id then { other with state } else other) !discussions;
                  `Assoc [ ("discussion_id", `String (discussion_url discussion)); ("resolved", `Bool (state = `Resolved)) ])
                (discussion_by raw)));
    };
  ]
