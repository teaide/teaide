open Jsonkit.Primitives

type version = { number : int; created_at : string [@key "createdAt"]; author_id : string [@key "authorId"] } [@@deriving to_json, jsonschema]

type page = {
  id : string;
  kind : string; [@key "type"]
  status : string;
  title : string;
  space_id : string; [@key "spaceId"]
  space_key : string; [@key "spaceKey"]
  parent_id : string option; [@key "parentId"]
  author : Demo_jira.author;
  version : version;
  web_url : string; [@key "webUrl"]
  body : string option; [@option] [@drop_default]
}
[@@deriving to_json, jsonschema]

type comment = { id : string; kind : string [@key "type"]; body : string; author : Demo_jira.author; created_at : string [@key "createdAt"] }
[@@deriving to_json, jsonschema]

type space = {
  id : string;
  key : string;
  name : string;
  kind : string; [@key "type"]
  description : string;
  homepage_id : string option; [@key "homepageId"]
}
[@@deriving to_json, jsonschema]

type 'a results = { results : 'a list } [@@deriving to_json, jsonschema]
type space_ref = { key : string } [@@deriving to_json, jsonschema]
type content = { id : string; kind : string [@key "type"]; title : string; space : space_ref } [@@deriving to_json, jsonschema]
type hit = { content : content; title : string; excerpt : string; last_modified : string [@key "lastModified"] } [@@deriving to_json, jsonschema]
type matches = { results : hit list; total_size : int [@key "totalSize"] } [@@deriving to_json, jsonschema]

type on_site = { cloud_id : string [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"] } [@@deriving of_json, jsonschema]

type page_kind = Page [@name "page"] [@@deriving of_json, jsonschema] [@@compact_variants]

type in_space = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  space_id : string; [@key "spaceId"] [@description "Space id or key"]
  content_type : page_kind option; [@key "contentType"] [@option] [@description "What to list; pages by default"]
}
[@@deriving of_json, jsonschema]

type on_page = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  content_id : string; [@key "contentId"] [@description "Page id"]
}
[@@deriving of_json, jsonschema]

type query = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  cql : string; [@description "CQL query"]
  limit : int; [@default 25] [@description "How many, 25 by default"]
}
[@@deriving of_json, jsonschema]

type create_page = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  space_id : string; [@key "spaceId"] [@description "Space id or key"]
  title : string; [@description "Title"]
  body : string; [@description "Markdown"]
  parent_id : string option; [@key "parentId"] [@option] [@description "The page to put it under"]
  content_type : page_kind option; [@key "contentType"] [@option] [@description "What to create; a page by default"]
}
[@@deriving of_json, jsonschema]

type update_page = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  content_id : string; [@key "contentId"] [@description "Page id"]
  title : string option; [@option] [@description "New title"]
  body : string option; [@option] [@description "New body, Markdown"]
}
[@@deriving of_json, jsonschema]

type create_comment = {
  cloud_id : string; [@key "cloudId"] [@description "Site cloudId from getAccessibleAtlassianResources"]
  content_id : string; [@key "contentId"] [@description "Page id"]
  body : string; [@description "Markdown"]
}
[@@deriving of_json, jsonschema]

let confluence (atlassian : World.Atlassian.t) (world : World.Confluence.t) =
  let pages = ref world.pages in
  let ( let* ) = Result.bind in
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
      author = Demo_jira.author page.author;
      version = { number = 1; created_at = stamp page.updated; author_id = Demo_jira.account page.author };
      web_url = Printf.sprintf "%s/wiki/spaces/%s/pages/%s" atlassian.url page.space page.id;
      body;
    }
  in
  let with_body (page : World.Confluence.page) = summary ~body:page.body page in
  let found id =
    Option.to_result ~none:(Tool.unknown "page" (`String id)) (List.find_opt (fun (page : World.Confluence.page) -> page.id = id) !pages)
  in
  let described_comment (page : World.Confluence.page) index (comment : World.Confluence.comment) =
    {
      id = Printf.sprintf "%s%02d" page.id (index + 1);
      kind = "footer";
      body = comment.body;
      author = Demo_jira.author comment.author;
      created_at = stamp comment.created;
    }
  in
  let replaced (changed : World.Confluence.page) =
    pages := List.map (fun (page : World.Confluence.page) -> if page.id = changed.id then changed else page) !pages;
    changed
  in
  [
    Tool.typed ~name:Demo_jira.resource_name ~about:Demo_jira.resource_about
      ~answer:(list_jsonschema Demo_jira.resource_jsonschema) Tool.Reads Derived.nothing (list_to_json Demo_jira.resource_to_json)
      (fun () -> Ok (Demo_jira.accessible atlassian));
    Tool.typed ~name:"listConfluenceSpaces" ~about:"Confluence spaces you can see."
      ~answer:(results_jsonschema space_jsonschema) Tool.Reads { schema = on_site_jsonschema; of_json = on_site_of_json } (results_to_json space_to_json)
      (fun ({ cloud_id } : on_site) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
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
        Ok { results });
    Tool.typed ~name:"listConfluenceContent" ~about:"The pages of a space, each with its parentId, so they draw as a tree."
      ~answer:(results_jsonschema page_jsonschema) Tool.Reads { schema = in_space_jsonschema; of_json = in_space_of_json } (results_to_json page_to_json)
      (fun ({ cloud_id; space_id; _ } : in_space) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        let* space = space_of space_id in
        let results = List.filter_map (fun (page : World.Confluence.page) -> if page.space = space.key then Some (summary page) else None) !pages in
        Ok { results });
    Tool.typed ~name:"getConfluenceContent" ~about:"A page with its body in Markdown."
      ~answer:(page_jsonschema) Tool.Reads { schema = on_page_jsonschema; of_json = on_page_of_json } (page_to_json)
      (fun ({ cloud_id; content_id } : on_page) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        Result.map with_body (found content_id));
    Tool.typed ~name:"searchConfluence" ~about:"Pages matching a CQL query, such as text ~ \"stripe\" AND space = TAX; plain words search titles and text."
      ~answer:(matches_jsonschema) Tool.Reads { schema = query_jsonschema; of_json = query_of_json } (matches_to_json)
      (fun ({ cloud_id; cql; limit } : query) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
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
          | Error (Jql.Unexpected _ | Ended) -> Demo_work.contains cql [ page.title; page.body ]
        in
        let matching = List.filter keeps !pages in
        let results =
          List.filteri (fun i _ -> i < limit) matching
          |> List.map (fun (page : World.Confluence.page) ->
                 {
                   content = { id = page.id; kind = "page"; title = page.title; space = { key = page.space } };
                   title = page.title;
                   excerpt = (if String.length page.body > 160 then String.sub page.body 0 160 ^ "…" else page.body);
                   last_modified = stamp page.updated;
                 })
        in
        Ok { results; total_size = List.length matching });
    Tool.typed ~name:"createConfluenceContent" ~about:"Create a page in a space, under parentId when given."
      ~answer:(page_jsonschema) Tool.Changes { schema = create_page_jsonschema; of_json = create_page_of_json } (page_to_json)
      (fun ({ cloud_id; space_id; title; body; parent_id; _ } : create_page) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        let* space = space_of space_id in
        let* parent =
          Option.fold ~none:(Ok None)
            ~some:(fun wanted ->
              if List.exists (fun (page : World.Confluence.page) -> page.id = wanted && page.space = space.key) !pages then Ok (Some wanted)
              else Error (Tool.unknown "page" (`String wanted)))
            parent_id
        in
        let next = 1 + List.fold_left (fun most (page : World.Confluence.page) -> max most (Option.value ~default:0 (int_of_string_opt page.id))) 0 !pages in
        let created =
          { World.Confluence.id = string_of_int next; space = space.key; parent; title; author = world.me; updated = now (); body; comments = [] }
        in
        pages := !pages @ [ created ];
        Ok (with_body created));
    Tool.typed ~name:"updateConfluenceContent" ~about:"Change a page's title or body."
      ~answer:(page_jsonschema) Tool.Changes { schema = update_page_jsonschema; of_json = update_page_of_json } (page_to_json)
      (fun ({ cloud_id; content_id; title; body } : update_page) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        let* page = found content_id in
        let changed =
          replaced
            {
              page with
              title = Option.value ~default:page.title title;
              body = Option.value ~default:page.body body;
              updated = now ();
            }
        in
        Ok (with_body changed));
    Tool.typed ~name:"listConfluenceComments" ~about:"The footer comments on a page, oldest first."
      ~answer:(results_jsonschema comment_jsonschema) Tool.Reads { schema = on_page_jsonschema; of_json = on_page_of_json } (results_to_json comment_to_json)
      (fun ({ cloud_id; content_id } : on_page) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        Result.map
          (fun (page : World.Confluence.page) ->
            { results = List.mapi (described_comment page) page.comments })
          (found content_id));
    Tool.typed ~name:"createConfluenceComment" ~about:"Add a footer comment to a page."
      ~answer:(comment_jsonschema) Tool.Changes { schema = create_comment_jsonschema; of_json = create_comment_of_json } (comment_to_json)
      (fun ({ cloud_id; content_id; body } : create_comment) ->
        let* _ = Demo_jira.at_site atlassian cloud_id in
        let* page = found content_id in
        let comment = { World.Confluence.author = world.me; created = now (); body } in
        let changed = replaced { page with comments = page.comments @ [ comment ] } in
        Ok (described_comment changed (List.length page.comments) comment));
  ]

let servers (world : World.t) : (string * (unit -> Tool.t list)) list = [ ("confluence", fun () -> confluence world.atlassian world.confluence) ]
