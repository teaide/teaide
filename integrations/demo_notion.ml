open Jsonkit.Primitives

module Wire = struct
  type option_value = {
    name : string;
    color : string;
  }
  [@@deriving to_json]

  type status_groups = {
    to_do : Derived.Foreign.t;
    in_progress : Derived.Foreign.t;
    complete : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type data_source_link = {
    data_source_url : string; [@key "dataSourceUrl"]
    display_properties : Derived.Foreign.t; [@key "displayProperties"]
    name : string;
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type data_source = {
    name : string;
    schema : Derived.Foreign.t;
    url : string;
  }
  [@@deriving to_json]

  type source_meta = {
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type page_title = {
    title : string;
  }
  [@@deriving to_json]

  type page_meta = {
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type page = {
    id : string;
    url : string;
    properties : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type page_hit = {
    id : string;
    title : string;
    url : string;
    type_ : string; [@key "type"]
    highlight : string;
    timestamp : string;
  }
  [@@deriving to_json]

  type source_hit = {
    id : string;
    title : string;
    url : string;
    type_ : string; [@key "type"]
    highlight : string;
    timestamp : string;
  }
  [@@deriving to_json]

  type search_reply = {
    results : Derived.Foreign.t;
    type_ : string; [@key "type"]
  }
  [@@deriving to_json]

  type link_preview = {
    type_ : string; [@key "type"]
    url : string;
    title : string;
    icon : string;
  }
  [@@deriving to_json]

  type previews = {
    results : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type query_response = {
    results : Derived.Foreign.t;
    has_more : bool;
  }
  [@@deriving to_json]

  type created_pages = {
    pages : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type discussions = {
    discussions : string;
  }
  [@@deriving to_json]

  type comment_ref = {
    id : string;
    discussion_id : string;
  }
  [@@deriving to_json]

  type discussion_state = {
    discussion_id : string;
    resolved : bool;
  }
  [@@deriving to_json]

  type fetched_source = {
    metadata : source_meta;
    title : string;
    url : string;
    text : string;
  }
  [@@deriving to_json]

  type fetched_page = {
    metadata : page_meta;
    title : string;
    url : string;
    text : string;
    page_last_edited_at : string;
  }
  [@@deriving to_json]
  type column = {
    name : string;
    kind : string; [@key "type"]
    groups : status_groups option; [@option] [@drop_default]
    options : option_value list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type updated_page = { page_id : string; warnings : string list option [@option] [@drop_default] } [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type page = { properties : Derived.Foreign.t option; [@option] icon : string option; [@option] content : string option [@option] } [@@deriving of_json]
    type parent = {
      page_id : string option; [@option]
      data_source_id : string option; [@option]
      database_id : string option; [@option]
    }
    [@@deriving of_json]
    type creation = { parent : parent option; [@option] pages : Derived.Foreign.t list option [@option] } [@@deriving of_json]

    type value = { value : string option [@option] } [@@deriving of_json]
    type predicate = { property : string option; [@option] value : value option; [@option] operator : string option [@option] } [@@deriving of_json]
    type filter = { filters : Derived.Foreign.t list option [@option] } [@@deriving of_json]
    type query = {
      mode : string option; [@option]
      query : string option; [@option]
      data_source_url : string option; [@option]
      filter : filter option; [@option]
      limit : int option; [@option]
    }
    [@@deriving of_json]
    type request = { data : query option [@option] } [@@deriving of_json]

    type replacement = {
      old_str : string option; [@option]
      new_str : string option; [@option]
      replace_all_matches : bool option; [@option]
    }
    [@@deriving of_json]
    type position = { kind : string option [@key "type"] [@option] } [@@deriving of_json]
    type update = {
      properties : Derived.Foreign.t option; [@option]
      content_updates : Derived.Foreign.t list option; [@option]
      position : position option; [@option]
    }
    [@@deriving of_json]
  end

end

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
    Option.to_result ~none:(Tool.unknown "page" (`Named raw)) (List.find_opt (fun ((page : World.Notion.page), _) -> page.id = id) !pages)
  in
  let changed (page : World.Notion.page) body =
    pages := List.map (fun (((other : World.Notion.page), _) as kept) -> if other.id = page.id then (page, body) else kept) !pages
  in
  let schema (database : World.Notion.database) =
    let option color name : Wire.option_value = { name; color } in
    let options color names = Derived.Foreign.of_json (list_to_json Wire.option_value_to_json (List.map (option color) names)) in
    let column (name, kind) : Wire.column =
      match kind with
      | World.Notion.Title -> { name; kind = "title"; groups = None; options = None }
      | Status { to_do; in_progress; complete } ->
          { name; kind = "status";
            groups = Some { to_do = options "default" to_do; in_progress = options "blue" in_progress; complete = options "green" complete };
            options = None }
      | Select names -> { name; kind = "select"; groups = None; options = Some (List.map (option "gray") names) }
      | Date -> { name; kind = "date"; groups = None; options = None }
      | Text -> { name; kind = "text"; groups = None; options = None }
    in
    (Derived.Keyed.to_json Wire.column_to_json (Keyed (List.map (fun (name, kind) -> (name, column (name, kind))) database.columns)) :> Yojson.Safe.t)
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
  let row_fields ((page : World.Notion.page), _) (database : World.Notion.database) =
    [ ("url", `String (url page.id)); ("createdTime", `String page.edited) ]
      @ List.concat_map
          (fun (name, kind) ->
            match kind with
            | World.Notion.Title -> [ (name, `String page.title) ]
            | Date ->
                let start = "date:" ^ name ^ ":start" in
                Option.fold ~none:[] ~some:(fun day -> [ (start, `String day); ("date:" ^ name ^ ":is_datetime", `Int 0) ]) (List.assoc_opt start page.properties)
            | Status _ | Select _ | Text -> Option.fold ~none:[] ~some:(fun value -> [ (name, `String value) ]) (List.assoc_opt name page.properties))
          database.columns
  in
  let object_of fields =
    Derived.Keyed.to_json Derived.Foreign.to_json (Keyed (List.map (fun (name, value) -> (name, Derived.Foreign.taken value)) fields))
  in
  let row entry database = (object_of (row_fields entry database) :> Yojson.Safe.t) in
  let rows (database : World.Notion.database) = List.filter (fun ((page : World.Notion.page), _) -> page.parent = World.Notion.Row database.id) !pages in
  let data_source (database : World.Notion.database) =
    let names = List.map fst database.columns in
    let view kind name =
      Yojson.Safe.to_string
        (Wire.data_source_link_to_json {
            data_source_url = ("{{collection://" ^ database.source ^ "}}");
            display_properties = Derived.Foreign.taken (`List (List.map (fun name -> `String name) names));
            name = name;
            type_ = kind;
          } :> Yojson.Safe.t)
    in
    String.concat "\n"
      [
        Printf.sprintf "<data-source url=\"{{collection://%s}}\">" database.source;
        "The title of this Data Source is: " ^ database.title;
        "";
        "Here is the database's configurable state:";
        "<data-source-state>";
        Yojson.Safe.to_string
          (Wire.data_source_to_json {
              name = database.title;
              schema = Derived.Foreign.taken (schema database);
              url = ("collection://" ^ database.source);
            } :> Yojson.Safe.t);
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
    (Wire.fetched_source_to_json {
        metadata = {
          type_ = "database";
        };
        title = database.title;
        url = (url database.id);
        text = (String.concat "\n"
               [
                 Printf.sprintf "<database url=\"{{%s}}\" inline=\"true\">" (url database.id);
                 "The title of this Database is: " ^ database.title;
                 ancestors (World.Notion.Under database.parent);
                 "Here are the Database's Data Sources:";
                 "<data-sources>";
                 data_source database;
                 "</database>";
               ]);
      } :> Yojson.Safe.t)
  in
  let fetched_page ((page : World.Notion.page), body) =
    let properties =
      match page.parent with
      | World.Notion.Row id ->
          Option.fold ~none:(Wire.page_title_to_json {
              title = page.title;
            } :> Yojson.Safe.t)
            ~some:(fun database -> (object_of (List.remove_assoc "url" (List.remove_assoc "createdTime" (row_fields (page, body) database))) :> Yojson.Safe.t))
            (database_by id)
      | Workspace | Under _ -> (Wire.page_title_to_json {
          title = page.title;
        } :> Yojson.Safe.t)
    in
    (Wire.fetched_page_to_json {
        metadata = {
          type_ = "page";
        };
        title = page.title;
        url = (url page.id);
        text = (String.concat "\n"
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
               ]);
        page_last_edited_at = page.edited;
      } :> Yojson.Safe.t)
  in
  let default value decoded = Result.value ~default:value decoded in
  let properties_of given =
    Option.value ~default:[] (Option.bind given (fun value -> Derived.Object.fields (Derived.Foreign.given value)))
  in
  let created ~parent (spec : Yojson.Safe.t) =
    let spec = default { Wire.Read.properties = None; icon = None; content = None } (Derived.read Wire.Read.page_of_json spec) in
    let properties = properties_of spec.properties in
    let text field = match field with `String value -> Some value | `Int n -> Some (string_of_int n) | `Float f -> Some (string_of_float f) | _ -> None in
    let title_key = match parent with World.Notion.Row id -> Option.fold ~none:"title" ~some:title_column (database_by id) | Workspace | Under _ -> "title" in
    let title = Option.value ~default:"Untitled" (Option.bind (List.assoc_opt title_key properties) text) in
    let id = String.concat "" (List.init 4 (fun part -> Printf.sprintf "%08x" (Hashtbl.hash (part, title, now (), List.length !pages) land 0xffffffff))) in
    let page =
      {
        World.Notion.id;
        title;
        icon = Option.value ~default:"" spec.icon;
        parent;
        author = "You";
        edited = now ();
        properties = List.filter_map (fun (name, value) -> if name = title_key then None else Option.map (fun value -> (name, value)) (text value)) properties;
        blocks = [];
      }
    in
    Hashtbl.replace page_title id title;
    pages := !pages @ [ (page, Option.value ~default:"" spec.content) ];
    (match parent with
    | Under above ->
        Result.iter
          (fun ((holder : World.Notion.page), body) -> changed holder (body ^ Printf.sprintf "\n<page url=\"%s\">%s</page>" (url id) (escaped title)))
          (found above)
    | Workspace | Row _ -> ());
    (Wire.page_to_json {
        id = (dashed id);
        url = (url id);
        properties = Derived.Foreign.of_json (object_of properties);
      } :> Yojson.Safe.t)
  in
  let discussion_url (discussion : World.Notion.discussion) = Printf.sprintf "discussion://%s/%s/%s" discussion.page discussion.page discussion.id in
  let discussion_by raw =
    let id = List.nth (List.rev (String.split_on_char '/' raw)) 0 in
    Option.to_result ~none:(Tool.unknown "discussion" (`Named raw)) (List.find_opt (fun (discussion : World.Notion.discussion) -> discussion.id = id) !discussions)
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
                      (Wire.page_hit_to_json {
                          id = (dashed page.id);
                          title = page.title;
                          url = (url page.id);
                          type_ = "page";
                          highlight = (highlight (snd entry));
                          timestamp = page.edited;
                        } :> Yojson.Safe.t) )
                else None)
              !pages
            @ List.filter_map
                (fun (database : World.Notion.database) ->
                  if contains database.title query && within = None then
                    Some
                      ( "",
                        (Wire.source_hit_to_json {
                            id = (dashed database.id);
                            title = database.title;
                            url = (url database.id);
                            type_ = "database";
                            highlight = "";
                            timestamp = "";
                          } :> Yojson.Safe.t) )
                  else None)
                databases
          in
          Ok
            (Wire.search_reply_to_json {
                results = Derived.Foreign.taken (`List (List.filteri (fun i _ -> i < size) (List.map snd (List.stable_sort (fun (a, _) (b, _) -> compare b a) hits))));
                type_ = "workspace_search";
              } :> Yojson.Safe.t));
    };
    {
      name = "notion-list-recent-pages";
      about = "Pages and databases the user recently viewed, most recent first.";
      access = Tool.Reads;
      fields = [ By_fields.optional "limit" `Integer "Maximum results to return (1-200)" ];
      run =
        (fun arguments ->
          let entry kind id title icon = (Wire.link_preview_to_json {
              type_ = kind;
              url = (url id ^ "?pvs=204");
              title = title;
              icon = icon;
            } :> Yojson.Safe.t) in
          let recent =
            List.filter_map
              (fun ((page : World.Notion.page), _) ->
                match page.parent with Row _ -> None | Workspace | Under _ -> Some (page.edited, entry "page" page.id page.title page.icon))
              !pages
            @ List.map (fun (database : World.Notion.database) -> ("", entry "database" database.id database.title "")) databases
          in
          let limit = By_fields.number arguments "limit" ~default:50 in
          Ok (Wire.previews_to_json {
              results = Derived.Foreign.taken (`List (List.filteri (fun i _ -> i < limit) (List.map snd (List.stable_sort (fun (a, _) (b, _) -> compare b a) recent))));
            } :> Yojson.Safe.t));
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
          let data : Wire.Read.query =
            Option.value ~default:{ mode = None; query = None; data_source_url = None; filter = None; limit = None }
              (Option.bind (Result.to_option (Derived.read Wire.Read.request_of_json arguments)) (fun request -> request.data))
          in
          let source =
            match (data.mode, data.query) with
            | Some "rows", _ -> Option.to_result ~none:{ Tool.code = "missing_argument"; id = Tool.Named "data_source_url"; text = "Missing data.data_source_url" } data.data_source_url
            | (Some "sql" | None), Some query -> (
                match Str.string_match (Str.regexp_case_fold "^ *select +\\* +from +[\"\\[]\\([^]\"]*\\)[]\"] *\\(limit +[0-9]+ *\\)?;? *$") query 0 with
                | true -> Ok (Str.matched_group 1 query)
                | false -> Error { Tool.code = "unsupported_query"; id = Tool.Named query; text = "The demo data sources only answer SELECT * FROM \"collection://…\"" })
            | Some other, _ -> Error { Tool.code = "unsupported_mode"; id = Tool.Named other; text = "The demo data sources answer the rows and sql modes" }
            | None, None -> Error { Tool.code = "missing_argument"; id = Tool.Named "data.query"; text = "Missing data.query" }
          in
          Result.bind source (fun source ->
              Result.bind (Option.to_result ~none:(Tool.unknown "data_source" (`Named source)) (database_by (key source))) (fun database ->
                  let filters = Option.fold ~none:[] ~some:(fun (filter : Wire.Read.filter) -> Option.value ~default:[] filter.filters) data.filter in
                  let kept =
                    List.fold_left
                      (fun kept filter ->
                        Result.bind kept (fun kept ->
                            let filter =
                              default { Wire.Read.property = None; value = None; operator = None } (Derived.Foreign.read Wire.Read.predicate_of_json filter)
                            in
                            let property = Option.value ~default:"" filter.property in
                            let wanted = Option.value ~default:"" (Option.bind filter.value (fun value -> value.value)) in
                            let value entry =
                              match List.assoc_opt property (row_fields entry database) with Some (`String text) -> text | _ -> ""
                            in
                            match filter.operator with
                            | Some ("status_is" | "enum_is" | "string_is") -> Ok (List.filter (fun entry -> value entry = wanted) kept)
                            | Some ("status_is_not" | "enum_is_not" | "string_is_not") -> Ok (List.filter (fun entry -> value entry <> wanted) kept)
                            | Some "string_contains" -> Ok (List.filter (fun entry -> contains (value entry) wanted) kept)
                            | other -> Error { Tool.code = "unsupported_filter"; id = Tool.Named (Option.value ~default:"" other); text = "The demo data sources filter by is, is not and contains" }))
                      (Ok (rows database)) filters
                  in
                  let limit = Option.value ~default:100 data.limit in
                  Result.map
                    (fun kept -> (Wire.query_response_to_json {
                        results = Derived.Foreign.taken (`List (List.filteri (fun i _ -> i < limit) (List.map (fun entry -> row entry database) kept)));
                        has_more = false;
                      } :> Yojson.Safe.t))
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
          let creation = default { Wire.Read.parent = None; pages = None } (Derived.read Wire.Read.creation_of_json arguments) in
          let parent : Wire.Read.parent =
            Option.value ~default:{ page_id = None; data_source_id = None; database_id = None } creation.parent
          in
          let parent =
            match (parent.page_id, parent.data_source_id, parent.database_id) with
            | Some page, _, _ -> Result.map (fun ((page : World.Notion.page), _) -> World.Notion.Under page.id) (found page)
            | None, Some source, _ ->
                let source = if String.starts_with ~prefix:"collection://" source then source else "collection://" ^ source in
                Option.to_result ~none:(Tool.unknown "data_source" (`Named source)) (Option.map (fun (database : World.Notion.database) -> World.Notion.Row database.id) (database_by source))
            | None, None, Some id -> Option.to_result ~none:(Tool.unknown "database" (`Named id)) (Option.map (fun (database : World.Notion.database) -> World.Notion.Row database.id) (database_by (key id)))
            | None, None, None -> Ok World.Notion.Workspace
          in
          Result.bind parent (fun parent ->
              match creation.pages with
              | Some (_ :: _ as specs) -> Ok (Wire.created_pages_to_json {
                  pages = Derived.Foreign.taken (`List (List.map (fun spec -> created ~parent (Derived.Foreign.given spec)) specs));
                } :> Yojson.Safe.t)
              | _ -> Error { Tool.code = "missing_argument"; id = Tool.Named "pages"; text = "Missing argument pages" }));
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
          let given : Wire.Read.update =
            default { Wire.Read.properties = None; content_updates = None; position = None } (Derived.read Wire.Read.update_of_json arguments)
          in
          Result.bind (By_fields.given arguments "page_id") (fun raw ->
              Result.bind (found raw) (fun ((page : World.Notion.page), body) ->
                  let touched = { page with edited = now () } in
                  let answer warnings =
                    (Wire.updated_page_to_json { page_id = dashed page.id; warnings = (match warnings with [] -> None | any -> Some any) } :> Yojson.Safe.t)
                  in
                  match By_fields.text arguments "command" with
                  | Some "update_properties" ->
                      let title_key = match page.parent with World.Notion.Row id -> Option.fold ~none:"title" ~some:title_column (database_by id) | Workspace | Under _ -> "title" in
                      let fields = properties_of given.properties in
                      let title = Option.value ~default:page.title (Option.bind (List.assoc_opt title_key fields) (function `String title -> Some title | _ -> None)) in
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
                      let updates = Option.value ~default:[] given.content_updates in
                      let body', missed =
                        List.fold_left
                          (fun (text, missed) update ->
                            let update : Wire.Read.replacement =
                              default { Wire.Read.old_str = None; new_str = None; replace_all_matches = None } (Derived.Foreign.read Wire.Read.replacement_of_json update)
                            in
                            let old = Option.value ~default:"" update.old_str and next = Option.value ~default:"" update.new_str in
                            let all = match update.replace_all_matches with Some true -> `All | _ -> `First in
                            Option.fold ~none:(text, old :: missed) ~some:(fun text -> (text, missed)) (if old = "" then None else replaced ~all text old next))
                          (body, []) updates
                      in
                      if List.length missed = List.length updates then Error { Tool.code = "no_match"; id = Tool.Named (String.concat ", " missed); text = "No content update matched the page" }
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
                          let at_start = match given.position with Some { kind = Some "start" } -> true | _ -> false in
                          changed touched (if at_start then content ^ "\n" ^ body else if body = "" then content else body ^ "\n" ^ content);
                          answer [])
                        (By_fields.given arguments "content")
                  | Some other -> Error { Tool.code = "unsupported_command"; id = Tool.Named other; text = "The demo pages take update_properties, update_content, replace_content and insert_content" }
                  | None -> Error { Tool.code = "missing_argument"; id = Tool.Named "command"; text = "Missing argument command" })));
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
                  (Wire.discussions_to_json {
                      discussions = xml;
                    } :> Yojson.Safe.t))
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
                              (Wire.comment_ref_to_json {
                                  id = (Printf.sprintf "%s-%d" grown.id (List.length grown.comments));
                                  discussion_id = (discussion_url grown);
                                } :> Yojson.Safe.t))
                            (discussion_by wanted)
                      | None ->
                          let anchor =
                            Option.fold ~none:(Ok "")
                              ~some:(fun selection ->
                                let start = List.hd (Str.split_delim (Str.regexp_string "...") selection) in
                                Option.to_result
                                  ~none:{ Tool.code = "no_match"; id = Tool.Named selection; text = "The selection is not on the page" }
                                  (List.find_opt (fun line -> start <> "" && contains line start) (String.split_on_char '\n' body)
                                  |> Option.map (fun line -> Str.global_replace (Str.regexp "^\\(- \\[[ x]\\] \\|- \\|## \\|> \\)") "" line)))
                              (By_fields.text arguments "selection_with_ellipsis")
                          in
                          Result.map
                            (fun anchor ->
                              let started = { World.Notion.id = Printf.sprintf "d%d" (List.length !discussions + 1); page = page.id; anchor; state = `Open; comments = [ comment ] } in
                              discussions := !discussions @ [ started ];
                              (Wire.comment_ref_to_json {
                                  id = (started.id ^ "-1");
                                  discussion_id = (discussion_url started);
                                } :> Yojson.Safe.t))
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
                  (Wire.discussion_state_to_json {
                      discussion_id = (discussion_url discussion);
                      resolved = (state = `Resolved);
                    } :> Yojson.Safe.t))
                (discussion_by raw)));
    };
  ]
