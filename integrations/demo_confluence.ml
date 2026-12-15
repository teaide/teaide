let confluence (atlassian : World.Atlassian.t) (world : World.Confluence.t) =
  let pages = ref world.pages in
  let ( let* ) = Result.bind in
  let cloud = By_fields.required "cloudId" `String "Site cloudId from getAccessibleAtlassianResources" in
  let space_id (space : World.Confluence.space) =
    string_of_int (65537 + Option.value ~default:0 (List.find_index (fun (other : World.Confluence.space) -> other.key = space.key) world.spaces))
  in
  let space_of wanted =
    Option.to_result ~none:(Tool.unknown "space" (`String wanted))
      (List.find_opt (fun (space : World.Confluence.space) -> space.key = String.uppercase_ascii wanted || space_id space = wanted) world.spaces)
  in
  let now () =
    let at = Unix.gmtime (Unix.time ()) in
    Printf.sprintf "%04d-%02d-%02dT%02d:%02d" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min
  in
  let stamp time = if String.length time = 10 then time ^ "T12:00:00.000Z" else time ^ ":00.000Z" in
  let summary (page : World.Confluence.page) =
    [
      ("id", `String page.id);
      ("type", `String "page");
      ("status", `String "current");
      ("title", `String page.title);
      ("spaceId", `String (Result.fold ~ok:space_id ~error:(fun _ -> "") (space_of page.space)));
      ("spaceKey", `String page.space);
      ("parentId", Option.fold ~none:`Null ~some:(fun parent -> `String parent) page.parent);
      ("author", Demo_jira.person page.author);
      ( "version",
        `Assoc [ ("number", `Int 1); ("createdAt", `String (stamp page.updated)); ("authorId", `String (Demo_jira.account page.author)) ] );
      ("webUrl", `String (Printf.sprintf "%s/wiki/spaces/%s/pages/%s" atlassian.url page.space page.id));
    ]
  in
  let found arguments =
    let* id = By_fields.given arguments "contentId" in
    Option.to_result ~none:(Tool.unknown "page" (`String id)) (List.find_opt (fun (page : World.Confluence.page) -> page.id = id) !pages)
  in
  let comment_json (page : World.Confluence.page) index (comment : World.Confluence.comment) =
    `Assoc
      [
        ("id", `String (Printf.sprintf "%s%02d" page.id (index + 1)));
        ("type", `String "footer");
        ("body", `String comment.body);
        ("author", Demo_jira.person comment.author);
        ("createdAt", `String (stamp comment.created));
      ]
  in
  let replaced (changed : World.Confluence.page) =
    pages := List.map (fun (page : World.Confluence.page) -> if page.id = changed.id then changed else page) !pages;
    changed
  in
  [
    Demo_jira.resources atlassian;
    {
      By_fields.name = "listConfluenceSpaces";
      about = "Confluence spaces you can see.";
      access = Tool.Reads;
      fields = [ cloud ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          Ok
            (`Assoc
               [
                 ( "results",
                   `List
                     (List.map
                        (fun (space : World.Confluence.space) ->
                          `Assoc
                            [
                              ("id", `String (space_id space));
                              ("key", `String space.key);
                              ("name", `String space.name);
                              ("type", `String "global");
                              ("description", `String space.about);
                              ( "homepageId",
                                Option.fold ~none:`Null
                                  ~some:(fun (page : World.Confluence.page) -> `String page.id)
                                  (List.find_opt (fun (page : World.Confluence.page) -> page.space = space.key && page.parent = None) !pages) );
                            ])
                        world.spaces) );
               ]));
    };
    {
      name = "listConfluenceContent";
      about = "The pages of a space, each with its parentId, so they draw as a tree.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "spaceId" `String "Space id or key"; By_fields.optional "contentType" (`Choice [ "page" ]) "What to list; pages by default" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          let* space = Result.bind (By_fields.given arguments "spaceId") space_of in
          Ok
            (`Assoc
               [
                 ( "results",
                   `List
                     (List.filter_map
                        (fun (page : World.Confluence.page) -> if page.space = space.key then Some (`Assoc (summary page)) else None)
                        !pages) );
               ]));
    };
    {
      name = "getConfluenceContent";
      about = "A page with its body in Markdown.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "contentId" `String "Page id" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          Result.map (fun (page : World.Confluence.page) -> `Assoc (summary page @ [ ("body", `String page.body) ])) (found arguments));
    };
    {
      name = "searchConfluence";
      about = "Pages matching a CQL query, such as text ~ \"stripe\" AND space = TAX; plain words search titles and text.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "cql" `String "CQL query"; By_fields.optional "limit" `Integer "How many, 25 by default" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          let* cql = By_fields.given arguments "cql" in
          let values (page : World.Confluence.page) = function
            | "text" -> [ page.title; page.body ]
            | "title" -> [ page.title ]
            | "space" -> page.space :: Result.fold ~ok:(fun (space : World.Confluence.space) -> [ space.name; space_id space ]) ~error:(fun _ -> []) (space_of page.space)
            | "type" -> [ "page" ]
            | "id" | "content" -> [ page.id ]
            | "creator" | "contributor" -> [ page.author; Demo_jira.account page.author ]
            | "parent" | "ancestor" -> Option.to_list page.parent
            | _ -> []
          in
          let keeps (page : World.Confluence.page) =
            match Jql.parse cql with
            | Ok (query, _) -> Jql.holds ~values:(values page) ~calls:(fun _ -> []) query
            | Error (Jql.Unexpected _ | Ended) -> Demo_work.searched arguments "cql" [ page.title; page.body ]
          in
          let matching = List.filter keeps !pages in
          let size = By_fields.number arguments "limit" ~default:25 in
          Ok
            (`Assoc
               [
                 ( "results",
                   `List
                     (List.map
                        (fun (page : World.Confluence.page) ->
                          `Assoc
                            [
                              ("content", `Assoc [ ("id", `String page.id); ("type", `String "page"); ("title", `String page.title); ("space", `Assoc [ ("key", `String page.space) ]) ]);
                              ("title", `String page.title);
                              ("excerpt", `String (if String.length page.body > 160 then String.sub page.body 0 160 ^ "…" else page.body));
                              ("lastModified", `String (stamp page.updated));
                            ])
                        (List.filteri (fun i _ -> i < size) matching)) );
                 ("totalSize", `Int (List.length matching));
               ]));
    };
    {
      name = "createConfluenceContent";
      about = "Create a page in a space, under parentId when given.";
      access = Tool.Changes;
      fields =
        [
          cloud;
          By_fields.required "spaceId" `String "Space id or key";
          By_fields.required "title" `String "Title";
          By_fields.required "body" `String "Markdown";
          By_fields.optional "parentId" `String "The page to put it under";
          By_fields.optional "contentType" (`Choice [ "page" ]) "What to create; a page by default";
        ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          let* space = Result.bind (By_fields.given arguments "spaceId") space_of in
          let* title = By_fields.given arguments "title" in
          let* body = By_fields.given arguments "body" in
          let* parent =
            Option.fold ~none:(Ok None)
              ~some:(fun wanted ->
                if List.exists (fun (page : World.Confluence.page) -> page.id = wanted && page.space = space.key) !pages then Ok (Some wanted)
                else Error (Tool.unknown "page" (`String wanted)))
              (By_fields.text arguments "parentId")
          in
          let next = 1 + List.fold_left (fun most (page : World.Confluence.page) -> max most (Option.value ~default:0 (int_of_string_opt page.id))) 0 !pages in
          let created =
            { World.Confluence.id = string_of_int next; space = space.key; parent; title; author = world.me; updated = now (); body; comments = [] }
          in
          pages := !pages @ [ created ];
          Ok (`Assoc (summary created @ [ ("body", `String body) ])));
    };
    {
      name = "updateConfluenceContent";
      about = "Change a page's title or body.";
      access = Tool.Changes;
      fields = [ cloud; By_fields.required "contentId" `String "Page id"; By_fields.optional "title" `String "New title"; By_fields.optional "body" `String "New body, Markdown" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          let* page = found arguments in
          let changed =
            replaced
              {
                page with
                title = Option.value ~default:page.title (By_fields.text arguments "title");
                body = Option.value ~default:page.body (By_fields.text arguments "body");
                updated = now ();
              }
          in
          Ok (`Assoc (summary changed @ [ ("body", `String changed.body) ])));
    };
    {
      name = "listConfluenceComments";
      about = "The footer comments on a page, oldest first.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "contentId" `String "Page id" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          Result.map (fun (page : World.Confluence.page) -> `Assoc [ ("results", `List (List.mapi (comment_json page) page.comments)) ]) (found arguments));
    };
    {
      name = "createConfluenceComment";
      about = "Add a footer comment to a page.";
      access = Tool.Changes;
      fields = [ cloud; By_fields.required "contentId" `String "Page id"; By_fields.required "body" `String "Markdown" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          let* page = found arguments in
          let* body = By_fields.given arguments "body" in
          let comment = { World.Confluence.author = world.me; created = now (); body } in
          let changed = replaced { page with comments = page.comments @ [ comment ] } in
          Ok (comment_json changed (List.length page.comments) comment));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list = [ ("confluence", fun () -> confluence world.atlassian world.confluence) ]
