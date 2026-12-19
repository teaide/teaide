open Jsonkit.Primitives

module Wire = struct
  type document = {
    type_ : string; [@key "type"]
    version : int;
    content : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type paragraph = {
    type_ : string; [@key "type"]
    content : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type text_node = {
    type_ : string; [@key "type"]
    text : string;
  }
  [@@deriving to_json]

  type status_category = {
    key : string;
    name : string;
    color_name : string; [@key "colorName"]
  }
  [@@deriving to_json]

  type sprint = {
    id : int;
    name : string;
    state : string;
    board_id : int; [@key "boardId"]
    goal : string;
    start_date : string; [@key "startDate"]
    end_date : string; [@key "endDate"]
  }
  [@@deriving to_json]

  type comment = {
    id : string;
    author : Derived.Foreign.t;
    body : Derived.Foreign.t;
    created : string;
    updated : string;
  }
  [@@deriving to_json]

  type issue_type = {
    name : string;
    subtask : bool;
  }
  [@@deriving to_json]

  type priority = {
    name : string;
  }
  [@@deriving to_json]

  type project = {
    id : string;
    key : string;
    name : string;
  }
  [@@deriving to_json]

  type issue_comments = {
    comments : Derived.Foreign.t;
    total : int;
    max_results : int; [@key "maxResults"]
    start_at : int; [@key "startAt"]
  }
  [@@deriving to_json]

  type issue = {
    id : string;
    key : string;
    self : string;
    fields : Derived.Foreign.t Derived.Keyed.t;
  }
  [@@deriving to_json]

  type projects = {
    values : Derived.Foreign.t;
    total : int;
    is_last : bool; [@key "isLast"]
  }
  [@@deriving to_json]

  type project_listing = {
    id : string;
    key : string;
    name : string;
    project_type_key : string; [@key "projectTypeKey"]
    style : string;
  }
  [@@deriving to_json]

  type comment_page = {
    comments : Derived.Foreign.t;
    start_at : int; [@key "startAt"]
    max_results : int; [@key "maxResults"]
    total : int;
  }
  [@@deriving to_json]

  type transitions = {
    transitions : Derived.Foreign.t;
  }
  [@@deriving to_json]

  type transition = {
    id : string;
    name : string;
    to_ : Derived.Foreign.t; [@key "to"]
    has_screen : bool; [@key "hasScreen"]
    is_available : bool; [@key "isAvailable"]
  }
  [@@deriving to_json]

  type identity = {
    account_id : string; [@key "accountId"]
  }
  [@@deriving to_json]

  type created = {
    id : string;
    key : string;
    self : string;
  }
  [@@deriving to_json]

  type status = {
    id : string;
    name : string;
    status_category : status_category; [@key "statusCategory"]
  }
  [@@deriving to_json]
  type search_page = {
    issues : Derived.Foreign.t list;
    is_last : bool; [@key "isLast"]
    next_page_token : string option; [@key "nextPageToken"] [@option] [@drop_default]
  }
  [@@deriving to_json]

  module Read = struct
    open Derived.Lenient

    type arguments = {
      fields : Derived.Foreign.t option; [@option]
      additional_fields : Derived.Foreign.t option; [@option]
      transition : Derived.Foreign.t option; [@option]
    }
    [@@deriving of_json]

    module Node_text = struct
      type t = Missing | Present of Derived.Foreign.t

      let of_json json = Present (Derived.Foreign.of_json json)
    end

    type node = {
      kind : string option; [@key "type"] [@option]
      text : Node_text.t; [@default Node_text.Missing]
      content : Derived.Foreign.t list option; [@option]
    }
    [@@deriving of_json]

    type selection = {
      name : string option; [@option]
      account_id : string option; [@key "accountId"] [@option]
      id : Derived.Foreign.t option; [@option]
    }
    [@@deriving of_json]
  end

end

open Jsonkit.Primitives

let account name = "557058:" ^ String.lowercase_ascii name
let stamp time = time ^ ":00.000+0000"

let now () =
  let at = Unix.gmtime (Unix.time ()) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min

let document text =
  (Wire.document_to_json {
      type_ = "doc";
      version = 1;
      content = Derived.Foreign.taken (`List
          (List.map
             (fun paragraph -> (Wire.paragraph_to_json {
                 type_ = "paragraph";
                 content = Derived.Foreign.taken (`List [ (Wire.text_node_to_json {
                 type_ = "text";
                 text = paragraph;
               } :> Yojson.Safe.t) ]);
               } :> Yojson.Safe.t))
             (List.filter (fun paragraph -> paragraph <> "") (String.split_on_char '\n' text))));
    } :> Yojson.Safe.t)

type author = {
  account_id : string; [@key "accountId"]
  display_name : string; [@key "displayName"]
  active : bool;
  account_type : string; [@key "accountType"]
}
[@@deriving to_json, jsonschema]

let author name = { account_id = account name; display_name = name; active = true; account_type = "atlassian" }
let person name = (author_to_json (author name) :> Yojson.Safe.t)

let at_site (atlassian : World.Atlassian.t) given =
  if List.mem given [ atlassian.cloud; atlassian.url; atlassian.name ^ ".atlassian.net" ] then Ok atlassian
  else Error (Tool.unknown "site" (`Named given))

let site atlassian arguments = Result.bind (By_fields.given arguments "cloudId") (at_site atlassian)

type resource = { id : string; url : string; name : string; scopes : string list; avatar_url : string [@key "avatarUrl"] }
[@@deriving to_json, jsonschema]

let accessible (atlassian : World.Atlassian.t) =
  [
    {
      id = atlassian.cloud;
      url = atlassian.url;
      name = atlassian.name;
      scopes = [ "read:jira-work"; "write:jira-work"; "read:confluence-content.all"; "write:confluence-content" ];
      avatar_url = "";
    };
  ]

let resource_name = "getAccessibleAtlassianResources"
let resource_about = "The Atlassian Cloud sites you can reach, with the cloudId every other tool takes."

let resources atlassian =
  {
    By_fields.name = resource_name;
    about = resource_about;
    access = Tool.Reads;
    fields = [];
    run = (fun _ -> Ok (list_to_json resource_to_json (accessible atlassian) : Yojson.Basic.t :> Yojson.Safe.t));
  }

let jira (atlassian : World.Atlassian.t) (world : World.Jira.t) =
  let issues = ref world.issues in
  let project_key, project_name = world.project in
  let number (issue : World.Jira.issue) =
    Option.value ~default:0 (Option.bind (List.nth_opt (String.split_on_char '-' issue.key) 1) int_of_string_opt)
  in
  let id issue = string_of_int (10000 + number issue) in
  let category (status : World.Jira.status) =
    match status.category with
    | World.Jira.To_do -> ("new", "To Do", "blue-gray")
    | In_progress -> ("indeterminate", "In Progress", "yellow")
    | Done -> ("done", "Done", "green")
  in
  let status_of (issue : World.Jira.issue) =
    Option.value
      ~default:{ World.Jira.id = "0"; name = issue.status; category = World.Jira.To_do }
      (List.find_opt (fun (status : World.Jira.status) -> status.name = issue.status) world.statuses)
  in
  let status_json (status : World.Jira.status) =
    let key, name, color = category status in
    (Wire.status_to_json {
        id = status.id;
        name = status.name;
        status_category = {
          key = key;
          name = name;
          color_name = color;
        };
      } :> Yojson.Safe.t)
  in
  let sprint_json (sprint : World.Jira.sprint) =
    (Wire.sprint_to_json {
        id = sprint.id;
        name = sprint.name;
        state = (match sprint.state with World.Jira.Active -> "active" | Future -> "future" | Closed -> "closed");
        board_id = 1;
        goal = sprint.goal;
        start_date = (stamp sprint.starts);
        end_date = (stamp sprint.ends);
      } :> Yojson.Safe.t)
  in
  let sprint_of id = List.find_opt (fun (sprint : World.Jira.sprint) -> sprint.id = id) world.sprints in
  let comment_json (issue : World.Jira.issue) index (comment : World.Jira.comment) =
    (Wire.comment_to_json {
        id = (Printf.sprintf "%d%02d" (number issue) index);
        author = Derived.Foreign.taken (person comment.author);
        body = Derived.Foreign.taken (document comment.body);
        created = (stamp comment.created);
        updated = (stamp comment.created);
      } :> Yojson.Safe.t)
  in
  let comments_json issue = `List (List.mapi (comment_json issue) issue.World.Jira.comments) in
  let fields_json (issue : World.Jira.issue) =
    [
      ("summary", `String issue.summary);
      ("issuetype", (Wire.issue_type_to_json {
          name = issue.kind;
          subtask = false;
        } :> Yojson.Safe.t));
      ("status", status_json (status_of issue));
      ("priority", (Wire.priority_to_json {
          name = issue.priority;
        } :> Yojson.Safe.t));
      ("assignee", Option.fold ~none:`Null ~some:person issue.assignee);
      ("reporter", person issue.reporter);
      ("created", `String (stamp issue.created));
      ("updated", `String (stamp issue.updated));
      ("labels", `List (List.map (fun label -> `String label) issue.labels));
      ("description", document issue.description);
      ("project", (Wire.project_to_json {
          id = "10000";
          key = project_key;
          name = project_name;
        } :> Yojson.Safe.t));
      ("customfield_10020", Option.fold ~none:`Null ~some:(fun sprint -> `List [ sprint_json sprint ]) (Option.bind issue.sprint sprint_of));
      ("customfield_10016", Option.fold ~none:`Null ~some:(fun points -> `Float (float_of_int points)) issue.points);
      ( "comment",
        (Wire.issue_comments_to_json {
            comments = Derived.Foreign.taken (comments_json issue);
            total = (List.length issue.comments);
            max_results = (List.length issue.comments);
            start_at = 0;
          } :> Yojson.Safe.t) );
    ]
  in
  let issue_json ~wanted (issue : World.Jira.issue) =
    let fields =
      Option.fold ~none:(fields_json issue)
        ~some:(fun names ->
          if List.exists (fun name -> name = "*all" || name = "*navigable") names then fields_json issue
          else List.filter (fun (name, _) -> List.mem name names) (fields_json issue))
        wanted
    in
    (Wire.issue_to_json {
        id = (id issue);
        key = issue.key;
        self = (atlassian.url ^ "/rest/api/3/issue/" ^ id issue);
        fields = Derived.Keyed.Keyed (List.map (fun (key, value) -> (key, Derived.Foreign.taken value)) fields);
      } :> Yojson.Safe.t)
  in
  let argument field json =
    Option.bind (Result.to_option (Derived.read Wire.Read.arguments_of_json json)) field
  in
  let wanted arguments =
    Option.bind (argument (fun given -> given.fields) arguments) (fun given ->
        match Derived.Foreign.given given with
        | `String names -> Some (List.map String.trim (String.split_on_char ',' names))
        | _ -> Result.to_option (Derived.Foreign.read Derived.Lenient.(list_of_json string_of_json) given))
  in
  let fields given =
    Option.bind given (fun value ->
        Result.to_option (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) value))
  in
  let selection decoder field json =
    Option.bind (Result.to_option (Derived.read Wire.Read.selection_of_json json)) (fun selected ->
        Option.bind (field selected) (fun value -> Result.to_option (Derived.Foreign.read decoder value)))
  in
  let found arguments =
    Result.bind (By_fields.given arguments "issueIdOrKey") (fun wanted ->
        Option.to_result ~none:(Tool.unknown "issue" (`Named wanted))
          (List.find_opt (fun issue -> String.uppercase_ascii wanted = issue.World.Jira.key || wanted = id issue) !issues))
  in
  let replaced (changed : World.Jira.issue) =
    issues := List.map (fun (issue : World.Jira.issue) -> if issue.key = changed.key then changed else issue) !issues;
    changed
  in
  let ( let* ) = Result.bind in
  let edited (issue : World.Jira.issue) fields =
    let rec plain value =
      match Derived.Foreign.given value with
      | `String text -> text
      | _ -> (
          match Derived.Foreign.read Wire.Read.node_of_json value with
          | Ok { kind; text; content } ->
              let separator = if kind = Some "doc" then "\n" else "" in
              let parts = match text with Missing -> Option.value ~default:[] content | Present value -> [ value ] in
              String.concat separator (List.map plain parts)
          | Error _ -> "")
    in
    let failure code id text = Error { Tool.code; id; text } in
    List.fold_left
      (fun (so_far : (World.Jira.issue, Tool.failure) result) (name, value) ->
        let* issue = so_far in
        match (name, value) with
        | "summary", `String summary -> Ok { issue with summary }
        | "description", description -> Ok { issue with description = plain (Derived.Foreign.taken description) }
        | "assignee", `Null -> Ok { issue with assignee = None }
        | "assignee", chosen -> (
            let wanted = Option.bind (Result.to_option (Derived.read Wire.Read.selection_of_json chosen)) (fun selected -> selected.account_id) in
            match List.find_opt (fun name -> Some (account name) = wanted || Some name = wanted) world.people with
            | Some name -> Ok { issue with assignee = Some name }
            | None -> Error (Tool.unknown "user" (`Named (Option.value ~default:"" wanted))))
        | "priority", chosen ->
            Option.fold ~none:(failure "missing_argument" (Tool.Named "priority.name") "Missing priority name")
              ~some:(fun priority -> Ok { issue with priority })
              (Option.bind (Result.to_option (Derived.read Wire.Read.selection_of_json chosen)) (fun selected -> selected.name))
        | "labels", (`List _ as labels) ->
            let labels = Result.value ~default:[] (Derived.read Derived.Lenient.(list_of_json string_of_json) labels) in
            Ok { issue with labels }
        | "customfield_10020", `Null -> Ok { issue with sprint = None }
        | "customfield_10020", chosen -> (
            let wanted =
              match chosen with
              | `Int sprint -> Some sprint
              | `String sprint -> int_of_string_opt sprint
              | _ -> selection int_of_json (fun selected -> selected.id) chosen
            in
            match Option.bind wanted sprint_of with
            | Some { state = World.Jira.Active | Future; id; _ } -> Ok { issue with sprint = Some id }
            | Some { state = Closed; id; _ } -> failure "sprint_closed" (Tool.Numbered id) "The sprint is closed"
            | None -> Error (Tool.unknown "sprint" (`Named (Yojson.Safe.to_string chosen))))
        | "customfield_10016", `Null -> Ok { issue with points = None }
        | "customfield_10016", `Int points -> Ok { issue with points = Some (int_of_float (float_of_int points)) }
        | "customfield_10016", `Float points -> Ok { issue with points = Some (int_of_float points) }
        | field, _ -> failure "field_not_editable" (Tool.Named field) ("Field " ^ field ^ " cannot be set"))
      (Ok issue) fields
  in
  let touched (issue : World.Jira.issue) = { issue with updated = now () } in
  [
    resources atlassian;
    {
      By_fields.name = "listJiraProjects";
      about = "Jira projects (spaces) you can see on the site.";
      access = Tool.Reads;
      fields = [ By_fields.required "cloudId" `String "Site cloudId from getAccessibleAtlassianResources" ];
      run =
        (fun arguments ->
          Result.map
            (fun _ ->
              (Wire.projects_to_json {
                  values = Derived.Foreign.taken (`List
                      [
                        (Wire.project_listing_to_json {
                            id = "10000";
                            key = project_key;
                            name = project_name;
                            project_type_key = "software";
                            style = "classic";
                          } :> Yojson.Safe.t);
                      ]);
                  total = 1;
                  is_last = true;
                } :> Yojson.Safe.t))
            (site atlassian arguments));
    };
    {
      name = "searchJiraIssuesUsingJql";
      about =
        "Issues matching a JQL query, as Jira's /search/jql answers. Without fields it returns summary, description, status, issuetype, priority and created.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId from getAccessibleAtlassianResources";
          By_fields.required "jql" `String "For example: project = TAX AND sprint in openSprints() ORDER BY rank";
          By_fields.optional "maxResults" `Integer "Issues per page, 50 by default";
          By_fields.optional "nextPageToken" `String "The token of the next page from the previous answer";
          By_fields.optional "fields" `Strings "Fields to return, such as summary, status, assignee, customfield_10020 (sprint)";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let* jql = By_fields.given arguments "jql" in
          let* query, order =
            Result.map_error
              (fun error ->
                {
                  Tool.code = "invalid_jql";
                  id = Tool.Named jql;
                  text = (match error with Jql.Unexpected token -> "The JQL query is not valid near " ^ token | Ended -> "The JQL query ends too early");
                })
              (Jql.parse jql)
          in
          let sprints states = List.filter_map (fun (sprint : World.Jira.sprint) -> if List.mem sprint.state states then Some (string_of_int sprint.id) else None) world.sprints in
          let calls = function
            | "currentuser" -> [ world.me; account world.me ]
            | "opensprints" -> sprints [ World.Jira.Active; Future ]
            | "futuresprints" -> sprints [ Future ]
            | "closedsprints" -> sprints [ Closed ]
            | _ -> []
          in
          let values (issue : World.Jira.issue) = function
            | "project" -> [ project_key; project_name ]
            | "key" | "issuekey" | "id" -> [ issue.key; id issue ]
            | "status" -> [ issue.status ]
            | "statuscategory" ->
                let key, name, _ = category (status_of issue) in
                [ key; name ]
            | "assignee" -> Option.fold ~none:[] ~some:(fun name -> [ name; account name ]) issue.assignee
            | "reporter" -> [ issue.reporter; account issue.reporter ]
            | "type" | "issuetype" -> [ issue.kind ]
            | "priority" -> [ issue.priority ]
            | "labels" | "label" -> issue.labels
            | "sprint" ->
                Option.fold ~none:[] ~some:(fun (sprint : World.Jira.sprint) -> [ string_of_int sprint.id; sprint.name ]) (Option.bind issue.sprint sprint_of)
            | "summary" -> [ issue.summary ]
            | "description" -> [ issue.description ]
            | "comment" -> List.map (fun (comment : World.Jira.comment) -> comment.body) issue.comments
            | "text" -> issue.summary :: issue.description :: List.map (fun (comment : World.Jira.comment) -> comment.body) issue.comments
            | _ -> []
          in
          let rank priority =
            Option.value ~default:2
              (List.assoc_opt priority [ ("Highest", 0); ("Critical", 0); ("High", 1); ("Medium", 2); ("Low", 3); ("Lowest", 4) ])
          in
          let place (issue : World.Jira.issue) =
            Option.value ~default:0
              (List.find_index (fun (status : World.Jira.status) -> status.name = issue.status) world.statuses)
          in
          let compare_by (field, direction) (a : World.Jira.issue) (b : World.Jira.issue) =
            let order =
              match field with
              | "key" | "issuekey" | "id" -> compare (number a) (number b)
              | "priority" -> compare (rank b.priority) (rank a.priority)
              | "status" -> compare (place a) (place b)
              | "created" -> compare a.created b.created
              | "updated" -> compare a.updated b.updated
              | other -> compare (values a other) (values b other)
            in
            match direction with Jql.Ascending -> order | Descending -> -order
          in
          let matching =
            List.stable_sort
              (fun a b -> List.fold_left (fun so_far key -> if so_far <> 0 then so_far else compare_by key a b) 0 order)
              (List.filter (fun issue -> Jql.holds ~values:(values issue) ~calls query) !issues)
          in
          let size = max 1 (By_fields.number arguments "maxResults" ~default:50) in
          let start = Option.value ~default:0 (Option.bind (By_fields.text arguments "nextPageToken") int_of_string_opt) in
          let page = List.filteri (fun i _ -> i >= start && i < start + size) matching in
          let fields = Option.value ~default:[ "summary"; "description"; "status"; "issuetype"; "priority"; "created" ] (wanted arguments) in
          let last = start + size >= List.length matching in
          Ok
            (Wire.search_page_to_json
               {
                 issues = List.map (fun issue -> Derived.Foreign.taken (issue_json ~wanted:(Some fields) issue)) page;
                 is_last = last;
                 next_page_token = (if last then None else Some (string_of_int (start + size)));
               }
              :> Yojson.Safe.t));
    };
    {
      name = "getJiraIssue";
      about = "One issue by key or id with all its fields, comments included.";
      access = Tool.Reads;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId";
          By_fields.required "issueIdOrKey" `String "Issue key, like TAX-131";
          By_fields.optional "fields" `Strings "Fields to return; all by default";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          Result.map (issue_json ~wanted:(wanted arguments)) (found arguments));
    };
    {
      name = "listJiraIssueComments";
      about = "The comments on an issue, oldest first.";
      access = Tool.Reads;
      fields = [ By_fields.required "cloudId" `String "Site cloudId"; By_fields.required "issueIdOrKey" `String "Issue key" ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          Result.map
            (fun (issue : World.Jira.issue) ->
              (Wire.comment_page_to_json {
                  comments = Derived.Foreign.taken (comments_json issue);
                  start_at = 0;
                  max_results = 100;
                  total = (List.length issue.comments);
                } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "listJiraIssueTransitions";
      about = "The workflow transitions the issue can take now, each with the status it leads to.";
      access = Tool.Reads;
      fields = [ By_fields.required "cloudId" `String "Site cloudId"; By_fields.required "issueIdOrKey" `String "Issue key" ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          Result.map
            (fun (issue : World.Jira.issue) ->
              (Wire.transitions_to_json {
                  transitions = Derived.Foreign.taken (`List
                      (List.filter_map
                         (fun (status : World.Jira.status) ->
                           if status.name = issue.status then None
                           else
                             Some
                               (Wire.transition_to_json {
                                   id = status.id;
                                   name = status.name;
                                   to_ = Derived.Foreign.taken (status_json status);
                                   has_screen = false;
                                   is_available = true;
                                 } :> Yojson.Safe.t))
                         world.statuses));
                } :> Yojson.Safe.t))
            (found arguments));
    };
    {
      name = "transitionJiraIssue";
      about = "Move an issue along its workflow by a transition id from listJiraIssueTransitions.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId";
          By_fields.required "issueIdOrKey" `String "Issue key";
          By_fields.required "transition" `Object "The transition, as {\"id\": \"21\"}";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let* issue = found arguments in
          let chosen =
            Option.bind (argument (fun given -> given.transition) arguments) (fun given ->
                Option.bind
                  (Result.to_option (Derived.Foreign.read Wire.Read.selection_of_json given))
                  (fun selected ->
                    Option.bind selected.id (fun value ->
                        match Derived.Foreign.given value with
                        | `String id -> Some id
                        | `Int id -> Some (string_of_int id)
                        | _ -> None)))
          in
          let* transition = Option.to_result ~none:{ Tool.code = "missing_argument"; id = Tool.Named "transition.id"; text = "Missing transition id" } chosen in
          Option.fold
            ~none:(Error (Tool.unknown "transition" (`Named transition)))
            ~some:(fun (status : World.Jira.status) -> Ok (issue_json ~wanted:None (replaced (touched { issue with status = status.name }))))
            (List.find_opt (fun (status : World.Jira.status) -> status.id = transition && status.name <> issue.status) world.statuses));
    };
    {
      name = "editJiraIssue";
      about =
        "Change an issue's fields: summary, description, assignee {accountId} or null, priority {name}, labels, customfield_10020 (sprint id, or null for the backlog), customfield_10016 (story points).";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId";
          By_fields.required "issueIdOrKey" `String "Issue key";
          By_fields.required "fields" `Object "The fields to set, by field id";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let* issue = found arguments in
          let* changed =
            match fields (argument (fun given -> given.fields) arguments) with
            | Some (Derived.Keyed.Keyed fields) -> edited issue (List.map (fun (name, value) -> (name, Derived.Foreign.given value)) fields)
            | None -> Error { Tool.code = "missing_argument"; id = Tool.Named "fields"; text = "Missing argument fields" }
          in
          Ok (issue_json ~wanted:None (replaced (touched changed))));
    };
    {
      name = "addOrEditJiraIssueComment";
      about = "Add a comment to an issue, or edit one of yours by its commentId.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId";
          By_fields.required "issueIdOrKey" `String "Issue key";
          By_fields.required "commentBody" `String "The comment, in plain text or Markdown";
          By_fields.optional "commentId" `String "The comment to edit; leave out to add one";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let* issue = found arguments in
          let* body = By_fields.given arguments "commentBody" in
          let numbered = List.mapi (fun index comment -> (Printf.sprintf "%d%02d" (number issue) index, comment)) issue.comments in
          let* comments =
            Option.fold
              ~none:(Ok (issue.comments @ [ { World.Jira.author = world.me; created = now (); body } ]))
              ~some:(fun wanted ->
                if List.mem_assoc wanted numbered then Ok (List.map (fun (id, comment) -> if id = wanted then { comment with World.Jira.body } else comment) numbered)
                else Error (Tool.unknown "comment" (`Named wanted)))
              (By_fields.text arguments "commentId")
          in
          let changed = replaced (touched { issue with comments }) in
          let index = Option.value ~default:(List.length comments - 1) (Option.bind (By_fields.text arguments "commentId") (fun wanted -> List.find_index (fun (id, _) -> id = wanted) numbered)) in
          Ok (comment_json changed index (List.nth comments index)));
    };
    {
      name = "createJiraIssue";
      about = "Create an issue in a project; additional_fields takes the same fields as editJiraIssue.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "cloudId" `String "Site cloudId";
          By_fields.required "projectKey" `String "Project key, like TAX";
          By_fields.required "issueTypeName" `String "Story, Task or Bug";
          By_fields.required "summary" `String "Summary";
          By_fields.optional "description" `String "Description, plain text or Markdown";
          By_fields.optional "assignee_account_id" `String "Assignee's accountId";
          By_fields.optional "additional_fields" `Object "More fields by id, such as priority or customfield_10020";
        ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let* project = By_fields.given arguments "projectKey" in
          let* () = if String.uppercase_ascii project = project_key then Ok () else Error (Tool.unknown "project" (`Named project)) in
          let* kind = By_fields.given arguments "issueTypeName" in
          let* summary = By_fields.given arguments "summary" in
          let first =
            Option.fold ~none:"To Do"
              ~some:(fun (status : World.Jira.status) -> status.name)
              (List.find_opt (fun (status : World.Jira.status) -> status.category = World.Jira.To_do) world.statuses)
          in
          let created =
            {
              World.Jira.key = Printf.sprintf "%s-%d" project_key (1 + List.fold_left (fun most issue -> max most (number issue)) 0 !issues);
              kind;
              summary;
              status = first;
              assignee = None;
              reporter = world.me;
              priority = "Medium";
              points = None;
              sprint = None;
              labels = [];
              created = now ();
              updated = now ();
              description = Option.value ~default:"" (By_fields.text arguments "description");
              comments = [];
            }
          in
          let* assigned =
            Option.fold ~none:(Ok created)
              ~some:(fun chosen -> edited created [ ("assignee", (Wire.identity_to_json {
                  account_id = chosen;
                } :> Yojson.Safe.t)) ])
              (By_fields.text arguments "assignee_account_id")
          in
          let* complete =
            match fields (argument (fun given -> given.additional_fields) arguments) with
            | Some (Derived.Keyed.Keyed fields) -> edited assigned (List.map (fun (name, value) -> (name, Derived.Foreign.given value)) fields)
            | None -> Ok assigned
          in
          issues := !issues @ [ complete ];
          Ok (Wire.created_to_json {
              id = (id complete);
              key = complete.key;
              self = (atlassian.url ^ "/rest/api/3/issue/" ^ id complete);
            } :> Yojson.Safe.t));
    };
    {
      name = "lookupJiraAccountId";
      about = "People on the site whose name contains the search string, with their accountId.";
      access = Tool.Reads;
      fields = [ By_fields.required "cloudId" `String "Site cloudId"; By_fields.required "searchString" `String "Part of a name" ];
      run =
        (fun arguments ->
          let* _ = site atlassian arguments in
          let wanted = String.lowercase_ascii (Option.value ~default:"" (By_fields.text arguments "searchString")) in
          let has name =
            let name = String.lowercase_ascii name and n = String.length wanted in
            let rec at i = i + n <= String.length name && (String.sub name i n = wanted || at (i + 1)) in
            at 0
          in
          Ok (`List (List.map person (List.filter has world.people))));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list = [ ("jira", fun () -> jira world.atlassian world.jira) ]
