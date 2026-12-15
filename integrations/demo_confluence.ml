open Jsonkit.Primitives

type version = { number : int; created_at : string [@key "createdAt"]; author_id : string [@key "authorId"] } [@@deriving to_json]

type page = {
  id : string;
  kind : string; [@key "type"]
  status : string;
  title : string;
  space_id : string; [@key "spaceId"]
  space_key : string; [@key "spaceKey"]
  parent_id : string option; [@key "parentId"]
  author : Derived.Foreign.t;
  version : version;
  web_url : string; [@key "webUrl"]
  body : string option; [@option] [@drop_default]
}
[@@deriving to_json]

type comment = { id : string; kind : string [@key "type"]; body : string; author : Derived.Foreign.t; created_at : string [@key "createdAt"] }
[@@deriving to_json]

type space = {
  id : string;
  key : string;
  name : string;
  kind : string; [@key "type"]
  description : string;
  homepage_id : string option; [@key "homepageId"]
}
[@@deriving to_json]

type 'a results = { results : 'a list } [@@deriving to_json]
type space_ref = { key : string } [@@deriving to_json]
type content = { id : string; kind : string [@key "type"]; title : string; space : space_ref } [@@deriving to_json]
type hit = { content : content; title : string; excerpt : string; last_modified : string [@key "lastModified"] } [@@deriving to_json]
type matches = { results : hit list; total_size : int [@key "totalSize"] } [@@deriving to_json]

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
  let summary ?body (page : World.Confluence.page) =
    {
      id = page.id;
      kind = "page";
      status = "current";
      title = page.title;
      space_id = Result.fold ~ok:space_id ~error:(fun _ -> "") (space_of page.space);
      space_key = page.space;
      parent_id = page.parent;
      author = Derived.Foreign.taken (Demo_jira.person page.author);
      version = { number = 1; created_at = stamp page.updated; author_id = Demo_jira.account page.author };
      web_url = Printf.sprintf "%s/wiki/spaces/%s/pages/%s" atlassian.url page.space page.id;
      body;
    }
  in
  let with_body (page : World.Confluence.page) = (page_to_json (summary ~body:page.body page) :> Yojson.Safe.t) in
  let found arguments =
    let* id = By_fields.given arguments "contentId" in
    Option.to_result ~none:(Tool.unknown "page" (`String id)) (List.find_opt (fun (page : World.Confluence.page) -> page.id = id) !pages)
  in
  let described_comment (page : World.Confluence.page) index (comment : World.Confluence.comment) =
    {
      id = Printf.sprintf "%s%02d" page.id (index + 1);
      kind = "footer";
      body = comment.body;
      author = Derived.Foreign.taken (Demo_jira.person comment.author);
      created_at = stamp comment.created;
    }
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
          let results =
            List.map
              (fun (space : World.Confluence.space) ->
                {
                  id = space_id space;
                  key = space.key;
                  name = space.name;
                  kind = "global";
                  description = space.about;
                  homepage_id = List.find_map (fun (page : World.Confluence.page) -> if page.space = space.key && page.parent = None then Some page.id else None) !pages;
                })
              world.spaces
          in
          Ok (results_to_json space_to_json { results } :> Yojson.Safe.t));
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
          let results = List.filter_map (fun (page : World.Confluence.page) -> if page.space = space.key then Some (summary page) else None) !pages in
          Ok (results_to_json page_to_json { results } :> Yojson.Safe.t));
    };
    {
      name = "getConfluenceContent";
      about = "A page with its body in Markdown.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "contentId" `String "Page id" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          Result.map with_body (found arguments));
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
          let results =
            List.filteri (fun i _ -> i < size) matching
            |> List.map (fun (page : World.Confluence.page) ->
                   {
                     content = { id = page.id; kind = "page"; title = page.title; space = { key = page.space } };
                     title = page.title;
                     excerpt = (if String.length page.body > 160 then String.sub page.body 0 160 ^ "…" else page.body);
                     last_modified = stamp page.updated;
                   })
          in
          Ok (matches_to_json { results; total_size = List.length matching } :> Yojson.Safe.t));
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
          Ok (with_body created));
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
          Ok (with_body changed));
    };
    {
      name = "listConfluenceComments";
      about = "The footer comments on a page, oldest first.";
      access = Tool.Reads;
      fields = [ cloud; By_fields.required "contentId" `String "Page id" ];
      run =
        (fun arguments ->
          let* _ = Demo_jira.site atlassian arguments in
          Result.map
            (fun (page : World.Confluence.page) ->
              (results_to_json comment_to_json { results = List.mapi (described_comment page) page.comments } :> Yojson.Safe.t))
            (found arguments));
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
          Ok (comment_to_json (described_comment changed (List.length page.comments) comment) :> Yojson.Safe.t));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list = [ ("confluence", fun () -> confluence world.atlassian world.confluence) ]
