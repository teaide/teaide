(** The type of a payload field. *)
type ty =
  | String
  | Int
  | Float
  | Option of ty
  | List of ty
  | Id of string  (** A string id of the named kind, e.g. ["goal"] for [goal_id]. *)
  | Record of string  (** A record declared in [records], by name. *)
  | Variant of string  (** A variant declared in [variants], by name. *)
  | Json  (** Any JSON, passed through untouched (a widget tree). *)

type field = { name : string; ty : ty }

(** A message on the wire: its kind, e.g. ["goal.created"], and its payload. *)
type message = { kind : string; fields : field list }

(** A command a client sends: its kind, a one-line description of what it does, and its payload. *)
type command = { kind : string; about : string; fields : field list }

(** A named record used inside payloads. *)
type record = { name : string; fields : field list }

(** What one case of a variant carries; every variant is written in jsonkit's compact form. *)
type carried =
  | Bare  (** Nothing: [tag]. *)
  | Value of ty  (** One value: [[tag, value]]. *)
  | Fields of field * field list  (** An inline record: [[tag, {fields}]]. *)

(** One case of a variant: its wire tag, its constructor name, and what it carries. *)
type case = { tag : string; constructor : string; carries : carried }

(** A named sum type used inside payloads. *)
type variant = { name : string; cases : case list }

(** Everything the generator emits. [replies] go to one client and are never logged. *)
type t = {
  ids : string list;
  records : record list;
  variants : variant list;
  events : message list;
  commands : command list;
  replies : message list;
}

let message_of_command ({ kind; fields; _ } : command) = { kind; fields }

let protocol =
  let field name ty = { name; ty } in
  let case tag fields =
    {
      tag;
      constructor = tag;
      carries = (match fields with [] -> Bare | first :: rest -> Fields (first, rest));
    }
  in
  let named tag constructor fields =
    { tag; constructor; carries = (match fields with [] -> Bare | first :: rest -> Fields (first, rest)) }
  in
  {
    ids = [ "session"; "goal"; "agent"; "diff"; "decision"; "widget"; "person"; "comment"; "consent"; "schedule"; "question"; "conversation"; "device"; "proposal"; "pull"; "access"; "shot"; "interjection"; "clip"; "groom"; "remark" ];
    records =
      [
        { name = "hunk"; fields = [ field "file" String; field "before" String; field "after" String ] };
        { name = "plan_step"; fields = [ field "title" String; field "stage" (Variant "plan_stage") ] };
        { name = "plan_line"; fields = [ field "title" String; field "progress" (Variant "plan_progress") ] };
        { name = "groom_side"; fields = [ field "name" String; field "brand" String ] };
        { name = "groom_line"; fields = [ field "by" (Variant "groom_seat"); field "text" String ] };
        { name = "groom_exchange"; fields = [ field "lines" (List (Record "groom_line")) ] };
        { name = "groom_option"; fields = [ field "title" String; field "reason" String; field "by" (List (Variant "groom_seat")) ] };
        { name = "groom_question"; fields = [ field "question" String; field "options" (List (Record "groom_option")) ] };
        { name = "groom_talk"; fields = [ field "said" String; field "questions" (List (Record "groom_question")); field "settled" (List (Record "groom_exchange")) ] };
        { name = "groom_step_line"; fields = [ field "text" String; field "place" (Option (Record "citation")) ] };
        {
          name = "groom_task";
          fields =
            [
              field "title" String;
              field "goal" String;
              field "within" (List String);
              field "without" (List String);
              field "steps" (List (Record "groom_step_line"));
              field "done_when" (List String);
            ];
        };
        {
          name = "groom";
          fields =
            [
              field "groom" (Id "groom");
              field "conversation" (Id "conversation");
              field "turn" String;
              field "after" String;
              field "words" String;
              field "first" (Record "groom_side");
              field "second" (Record "groom_side");
              field "partner" (Variant "configured_model");
              field "stage" (Variant "groom_stage");
            ];
        };
        { name = "blob"; fields = [ field "bytes" Int; field "digest" String ] };
        { name = "phone_ask"; fields = [ field "pairing" String; field "name" String; field "code" String; field "expires" Float ] };
        { name = "invited_chat"; fields = [ field "title" String; field "branch" (Option String) ] };
        { name = "secret_found"; fields = [ field "kind" (Variant "secret_kind"); field "place" (Variant "secret_place") ] };
        {
          name = "invitation";
          fields =
            [
              field "host" String;
              field "project" String;
              field "folder" String;
              field "expires" Int;
              field "scope" (Variant "invite_scope");
              field "chat" (Option (Record "invited_chat"));
            ];
        };
        {
          name = "unshown_file";
          fields = [ field "file" String; field "reason" (Variant "unshown"); field "before" (Option (Record "blob")); field "after" (Option (Record "blob")) ];
        };
        { name = "steerer"; fields = [ field "person" String; field "name" String ] };
        { name = "steering"; fields = [ field "by" (List String) ] };
        {
          name = "context_item";
          fields = [ field "source" (Variant "context_source"); field "fit" (Variant "fit"); field "bytes" Int ];
        };
        {
          name = "rule_applied";
          fields =
            [ field "path" String; field "scope" (Variant "rule_scope"); field "reason" (Variant "rule_reason"); field "fit" (Variant "fit") ];
        };
        { name = "citation"; fields = [ field "path" String; field "line" (Option Int) ] };
        {
          name = "design_finding";
          fields = [ field "check" (Variant "design_check"); field "severity" (Variant "design_severity"); field "summary" String; field "places" (List String) ];
        };
        { name = "pane_size"; fields = [ field "pane" String; field "size" Int ] };
        { name = "tab_group"; fields = [ field "tabs" (List String); field "active" String ] };
        { name = "split_sizes"; fields = [ field "split" String; field "panes" (List (Record "pane_size")) ] };
        { name = "pane_shown"; fields = [ field "pane" String; field "fold" (Variant "layout_fold") ] };
        { name = "stack_pick"; fields = [ field "host" String; field "item" String ] };
        { name = "review_marks"; fields = [ field "review" String; field "files" (List String) ] };
        { name = "view_place"; fields = [ field "view" String; field "place" (Variant "layout_place") ] };
        {
          name = "tile_space";
          fields =
            [
              field "space" Int;
              field "tiler" (Variant "tiler");
              field "axis" (Variant "tile_axis");
              field "zoom" (Variant "tile_zoom");
              field "tiles" (List String);
              field "focus" Int;
            ];
        };
        { name = "tile_tiling"; fields = [ field "spaces" (List (Record "tile_space")); field "current" Int ] };
        { name = "start_tile"; fields = [ field "key" String; field "size" (Variant "tile_size") ] };
        { name = "start_group"; fields = [ field "name" String; field "tiles" (List (Record "start_tile")) ] };
        { name = "start_screen"; fields = [ field "groups" (List (Record "start_group")) ] };
        { name = "home_edits"; fields = [ field "hidden" (List String); field "added" (List (Record "start_tile")) ] };
        {
          name = "chat_row";
          fields =
            [ field "session" (Variant "session_ref"); field "title" String; field "state" (Variant "chat_state"); field "last_model" (Option String);
              field "place" (Option (Record "chat_location"));
              field "filing" (Option (Variant "chat_filing"));
              field "origin" (Option (Variant "chat_origin")); field "touched" (Option Float) ];
        };
        { name = "workspace_choice"; fields = [ field "path" String; field "label" String ] };
        { name = "checkout"; fields = [ field "path" String; field "head" (Variant "checkout_head"); field "kind" (Variant "checkout_kind"); field "owner" (Variant "checkout_owner") ] };
        {
          name = "chat_project";
          fields = [ field "key" String; field "name" String; field "folder" String; field "kind" (Variant "project_kind"); field "checkouts" (List (Record "checkout")) ];
        };
        { name = "chat_location"; fields = [ field "project" String; field "name" String; field "kind" (Variant "project_kind"); field "checkout" (Record "checkout") ] };
        { name = "queued_chat_message"; fields = [ field "number" Int; field "text" String; field "by" (Record "steerer") ] };
        {
          name = "helper_begun";
          fields = [ field "helper" (Id "question"); field "name" String; field "task" String; field "model" String; field "brand" String ];
        };
        {
          name = "chat_helper";
          fields =
            [ field "helper" (Id "question"); field "name" String; field "model" String; field "brand" String; field "standing" (Variant "helper_standing");
              field "since" Float; field "until" (Option Float); field "did" (List (Variant "chat_action")) ];
        };
        {
          name = "live_command";
          fields = [ field "key" String; field "line" String; field "why" (Option String); field "seconds" Float; field "pulse" (Variant "command_pulse"); field "output" (Option String) ];
        };
        {
          name = "presence_person";
          fields = [ field "person" String; field "name" String; field "screen" (Option String); field "item" (Option String); field "typing" (Option String) ];
        };
        { name = "spend_line"; fields = [ field "payer" (Record "steerer"); field "agent" String; field "tokens" Int; field "cost" (Option Float) ] };
        {
          name = "chat_change";
          fields =
            [ field "diff" (Id "diff"); field "file" String; field "status" (Variant "change_status"); field "before" String; field "after" String;
              field "standing" (Variant "change_standing") ];
        };
        {
          name = "chat_changes";
          fields = [ field "session" (Variant "session_ref"); field "files" (List (Record "chat_change")); field "review" (Variant "edits_review"); field "pull" (Option (Record "pull_review")) ];
        };
        {
          name = "pulled";
          fields =
            [ field "host" String; field "repository" String; field "number" Int; field "title" String; field "author" String; field "base" String; field "head" String;
              field "url" String; field "checks" (Variant "pull_checks"); field "from" String; field "commit" String; field "folder" String ];
        };
        {
          name = "pull_remark";
          fields =
            [ field "remark" (Id "remark"); field "by" (Variant "remark_author"); field "path" String; field "line" (Variant "pull_line"); field "text" String;
              field "standing" (Variant "remark_standing") ];
        };
        {
          name = "pull_review";
          fields =
            [ field "pull" (Record "pulled"); field "files" (List (Record "chat_change")); field "more" Int; field "remarks" (List (Record "pull_remark"));
              field "answer" (Variant "review_answer"); field "words" String; field "standing" (Variant "sending") ];
        };
        { name = "applied_file"; fields = [ field "file" String; field "status" (Variant "change_status") ] };
        { name = "chat_tree_entry"; fields = [ field "path" String; field "name" String; field "depth" Int; field "kind" (Variant "tree_entry_kind") ] };
        { name = "chat_tree"; fields = [ field "entries" (List (Record "chat_tree_entry")); field "more" Int ] };
        { name = "chat_file"; fields = [ field "path" String; field "text" String ] };
        { name = "chat_hit"; fields = [ field "file" String; field "line" Int; field "snippet" String ] };
        { name = "chat_hits"; fields = [ field "hits" (List (Record "chat_hit")); field "more" Int ] };
        { name = "chat_upload"; fields = [ field "name" String; field "media" String; field "data" String ] };
        { name = "chat_attachment"; fields = [ field "file" String; field "name" String; field "media" String; field "item" (Option (Record "waiting_item")) ] };
        {
          name = "waiting_item";
          fields =
            [
              field "key" String;
              field "kind" (Variant "waiting_kind");
              field "source" (Variant "waiting_source");
              field "scope" String;
              field "title" String;
              field "meta" String;
              field "at" String;
              field "link" String;
              field "detail" (List String);
            ];
        };
        { name = "app_access_row"; fields = [ field "label" (Option String); field "detail" String ]; };
        { name = "app_access"; fields = [ field "rows" (List (Record "app_access_row")); field "excluded" (List String) ]; };
        {
          name = "chat_consent";
          fields =
            [ field "consent" (Id "consent"); field "asker" (Variant "asker"); field "call" (Variant "consent_call");
              field "steered" (Option (Record "steering")); field "reach" (Option (Variant "call_reach")); field "said" (Option String);
              field "control" (Option Json); field "binds" (Option (Variant "shell_grant")); field "since" Float ];
        };
        {
          name = "widget_revision";
          fields = [ field "widget" (Id "widget"); field "version" Int ];
        };
        {
          name = "chat_widget_preview";
          fields = [ field "question" (Id "question"); field "title" String; field "revision" (Record "widget_revision") ];
        };
        {
          name = "chat_thread";
          fields =
            [ field "session" (Variant "session_ref"); field "title" String; field "state" (Variant "chat_state"); field "entries" (List (Variant "chat_entry"));
              field "queued" (Option (List (Record "queued_chat_message")));
              field "consent" (Option (Record "chat_consent"));
              field "preview" (Option (Record "chat_widget_preview"));
              field "place" (Option (Record "chat_location"));
              field "filing" (Option (Variant "chat_filing"));
              field "history" (Variant "chat_history");
              field "room" (Option (Record "room")) ];
        };
        {
          name = "room_agent";
          fields =
            [
              field "key" String;
              field "name" String;
              field "brand" String;
              field "owner" (Record "steerer");
              field "lane" String;
              field "model" String;
              field "roles" (List (Variant "room_role"));
              field "allowed" (Option (List (Variant "room_role")));
              field "host" (Option (Record "brought_host"));
            ];
        };
        {
          name = "brought_rules";
          fields =
            [
              field "running" (Variant "brought_running");
              field "project_skills" (Variant "project_skills");
              field "own_skills" (Variant "own_skills");
              field "cap" (Option Int);
            ];
        };
        {
          name = "brought_terms";
          fields =
            [
              field "sight" (Variant "brought_sight");
              field "requests" (Variant "brought_requests");
              field "skills" (Variant "brought_skills");
              field "spend" Int;
              field "joining" (Option (Variant "brought_joining"));
            ];
        };
        {
          name = "brought_host";
          fields =
            [
              field "device" String;
              field "email" String;
              field "runtime" (Variant "brought_runtime");
              field "terms" (Record "brought_terms");
              field "skills" (List String);
              field "state" (Variant "brought_state");
            ];
        };
        {
          name = "agent_offer";
          fields = [ field "runtime" (Variant "brought_runtime"); field "backing" (Variant "brought_backing"); field "skills" (List String); field "instructions" (Option (List String)) ];
        };
        { name = "room_task"; fields = [ field "number" Int; field "title" String; field "claim" (Variant "room_claim") ] };
        { name = "room_definition"; fields = [ field "name" String; field "agent" String ] };
        { name = "room_work"; fields = [ field "agent" String; field "step" String; field "answering" (Variant "room_party") ] };
        {
          name = "room";
          fields =
            [
              field "branch" String;
              field "head" String;
              field "owner" (Record "steerer");
              field "agents" (List (Record "room_agent"));
              field "working" (List (Record "room_work"));
              field "plan" (List (Record "room_task"));
              field "behind" (List String);
              field "next_lease" Int;
            ];
        };
        { name = "callable_agent"; fields = [ field "name" String; field "brand" String; field "label" String; field "runs" (Variant "agent_runs") ] };
        { name = "offered_model"; fields = [ field "model" String; field "name" String; field "age" (Variant "model_age") ] };
        {
          name = "offered_models";
          fields =
            [
              field "claude" (List (Record "offered_model"));
              field "codex" (List (Record "offered_model"));
              field "anthropic" (List (Record "offered_model"));
            ];
        };
        {
          name = "project_models";
          fields =
            [
              field "default_label" (Option String);
              field "default_choice" (Option (Variant "configured_model"));
              field "profiles" (List (Variant "configured_model"));
              field "anthropic_key" (Variant "model_key");
              field "keyed" (List (Variant "model_brand"));
              field "build" (Variant "build_kind");
              field "dictation" (Variant "dictation_setting");
              field "offered" (Option (Record "offered_models"));
            ];
        };
        {
          name = "layout_sheet";
          fields =
            [
              field "name" String;
              field "sizes" (List (Record "split_sizes"));
              field "shown" (List (Record "pane_shown"));
              field "picks" (List (Record "stack_pick"));
              field "marks" (List (Record "review_marks"));
              field "placed" (List (Record "view_place"));
              field "maximized" (Option (Variant "frame_pane"));
              field "tiled" (Option (Record "tile_tiling"));
              field "start" (Option (Record "start_screen"));
              field "home" (Option (Record "home_edits"));
            ];
        };
        { name = "tab_documents"; fields = [ field "groups" (List (Record "tab_group")); field "focused" Int ] };
        { name = "held"; fields = [ field "surface" (Id "widget"); field "have" Int ] };
        { name = "painted"; fields = [ field "surface" (Id "widget"); field "version" Int ] };
        { name = "pointer"; fields = [ field "press" (Variant "press"); field "x" Float; field "y" Float ] };
        { name = "layer_entry"; fields = [ field "scope" (Variant "layer_scope"); field "path" String; field "hash" String ] };
        { name = "status_fact"; fields = [ field "id" String; field "text" String ] };
        {
          name = "attribution";
          fields = [ field "vendor" (Variant "vendor"); field "signal" (Variant "signal"); field "also" (List (Variant "signal")) ];
        };
        { name = "pull_check"; fields = [ field "name" String; field "app" String; field "state" (Variant "check_state") ] };
        { name = "linked_issue"; fields = [ field "number" Int; field "title" String ] };
        { name = "pull_commit"; fields = [ field "sha" String; field "headline" String; field "author" String ] };
        {
          name = "pull_file";
          fields = [ field "path" String; field "change" (Variant "file_change"); field "additions" Int; field "deletions" Int; field "patch" String ];
        };
        {
          name = "pull_note";
          fields = [ field "path" String; field "line" (Option Int); field "author" String; field "text" String; field "state" (Variant "note_state") ];
        };
        {
          name = "pull_snapshot";
          fields =
            [
              field "pull" (Id "pull");
              field "repository" String;
              field "number" Int;
              field "revision" String;
              field "updated" String;
              field "title" String;
              field "url" String;
              field "author" String;
              field "base" String;
              field "head" String;
              field "body" String;
              field "labels" (List String);
              field "attribution" (Record "attribution");
              field "asked_by" (Option String);
              field "task" (Option String);
              field "task_link" (Option String);
              field "checks" (List (Record "pull_check"));
              field "issues" (List (Record "linked_issue"));
              field "commits" (List (Record "pull_commit"));
              field "files" (List (Record "pull_file"));
              field "notes" (List (Record "pull_note"));
            ];
        };
        { name = "browser_box"; fields = [ field "x" Float; field "y" Float; field "width" Float; field "height" Float ] };
        { name = "browser_outline"; fields = [ field "box" (Record "browser_box"); field "tag" String ] };
        {
          name = "browser_pointer";
          fields = [ field "person" String; field "name" String; field "x" Float; field "y" Float; field "outline" (Option (Record "browser_outline")) ];
        };
        { name = "browser_mark"; fields = [ field "pin" Int; field "box" (Record "browser_box") ] };
        { name = "browser_crumb"; fields = [ field "node" Int; field "label" String ] };
        {
          name = "page_pick";
          fields =
            [
              field "target" (Variant "browser_target");
              field "selector" String;
              field "tag" String;
              field "box" (Record "browser_box");
              field "html" String;
              field "styles" String;
              field "crop" String;
              field "source" (Option String);
              field "path" (List (Record "browser_crumb"));
              field "url" String;
            ];
        };
        {
          name = "page_pin";
          fields =
            [
              field "pin" Int;
              field "by" (Record "steerer");
              field "session" (Variant "session_ref");
              field "url" String;
              field "target" (Variant "browser_target");
              field "selector" String;
              field "tag" String;
              field "box" (Record "browser_box");
              field "words" String;
              field "parts" (List (Variant "browser_part"));
              field "source" (Option String);
              field "crop" String;
            ];
        };
        { name = "page_pinned"; fields = [ field "pin" (Record "page_pin"); field "resolved" (Option (Variant "pin_resolver")) ] };
        { name = "browser_line"; fields = [ field "level" String; field "text" String ] };
        { name = "browser_request"; fields = [ field "verb" String; field "status" Int; field "path" String; field "ms" Int ] };
        { name = "browser_site"; fields = [ field "origin" String; field "cookies" Int ] };
      ];
    variants =
      [
        {
          name = "author";
          cases =
            [
              { tag = "agent"; constructor = "by_agent"; carries = Value (Id "agent") };
              { tag = "person"; constructor = "by_person"; carries = Bare };
              { tag = "widget"; constructor = "by_widget"; carries = Value (Id "widget") };
              { tag = "question"; constructor = "by_question"; carries = Value (Id "question") };
            ];
        };
        { name = "role"; cases = [ case "owner" []; case "guest" [] ] };
        {
          name = "team_role";
          cases = [ named "guest" "role_guest" []; named "member" "role_member" []; named "builder" "role_builder" []; named "approver" "role_approver" [] ];
        };
        { name = "seat"; cases = [ named "full" "seat_full" []; named "member" "seat_member" []; named "guest" "seat_guest" [] ] };
        {
          name = "review_item";
          cases =
            [
              named "diff" "item_diff" [ field "diff" (Id "diff") ];
              named "layer" "item_layer" [ field "proposal" (Id "proposal") ];
              named "access" "item_access" [ field "access" (Id "access") ];
              named "pull" "item_pull" [ field "pull" (Id "pull"); field "revision" String ];
            ];
        };
        { name = "verdict"; cases = [ named "approve" "verdict_approve" []; named "ask_changes" "verdict_changes" [ field "note" String ] ] };
        {
          name = "review_standing";
          cases =
            [
              named "approved" "standing_approved" [ field "by" (List String) ];
              named "changes_asked" "standing_changes" [ field "by" (List String) ];
              named "waiting" "standing_waiting" [ field "have" (List String); field "need" Int; field "owners" (List String) ];
            ];
        };
        {
          name = "entry";
          cases =
            [
              named "launch" "entered_launch" [];
              named "invite" "entered_invite" [ field "invite" String ];
              named "sso" "entered_sso" [ field "issuer" String ];
            ];
        };
        { name = "access_answer"; cases = [ named "allow" "allow_access" []; named "deny" "deny_access" [] ] };
        { name = "reach"; cases = [ case "remote" []; case "lan" []; case "local" [] ] };
        { name = "wifi_switch"; cases = [ named "on" "wifi_on" []; named "off" "wifi_off" [] ] };
        {
          name = "cloud_way";
          cases =
            [
              named "with" "cloud_with" [ field "provider" String ];
              named "at_work" "cloud_at_work" [ field "email" String ];
              named "by_name" "cloud_by_name" [ field "name" String ];
            ];
        };
        { name = "invite_audience"; cases = [ named "anyone" "audience_anyone" []; named "company" "audience_company" [] ] };
        { name = "company_rule"; cases = [ named "unless_chosen" "company_unless_chosen" []; named "only_company" "company_only" [] ] };
        {
          name = "company_act";
          cases =
            [
              named "found" "company_found" [ field "name" String; field "email" String ];
              named "check" "company_check" [];
              named "rule" "company_ruled" [ field "rule" (Variant "company_rule") ];
              named "admin" "company_admin" [ field "email" String ];
            ];
        };
        { name = "typing_state"; cases = [ named "typing" "typing_in" [ field "item" String ]; named "stopped" "typing_stopped" [] ] };
        { name = "invite_scope"; cases = [ named "project" "scope_project" []; named "chat" "scope_chat" [ field "chat" String ] ] };
        {
          name = "secret_kind";
          cases =
            List.map
              (fun tag -> named tag ("secret_" ^ tag) [])
              [
                "github_token";
                "gitlab_token";
                "slack_token";
                "anthropic_key";
                "openai_key";
                "stripe_key";
                "aws_key";
                "google_key";
                "npm_token";
                "bearer_token";
                "jwt";
                "private_key";
                "named_secret";
                "secrets_file";
              ];
        };
        { name = "secret_place"; cases = [ named "file" "secret_in_file" [ field "path" String ]; named "chat" "secret_in_chat" [ field "step" String ] ] };
        {
          name = "beyond_chat";
          cases =
            [
              named "chat" "beyond_other_chat" [];
              named "file" "beyond_file" [ field "path" String ];
              named "terminal" "beyond_terminal" [];
              named "kind" "beyond_kind" [ field "kind" String ];
            ];
        };
        { name = "revoker"; cases = [ case "by_owner" []; case "by_device" [] ] };
        { name = "push_ending"; cases = [ case "turned_off" []; case "expired" []; case "revoked" [] ] };
        {
          name = "subscription_refusal";
          cases =
            [
              case "not_json" [];
              case "not_https" [ field "endpoint" String ];
              case "unknown_service" [ field "host" String ];
              case "bad_key" [];
              case "bad_secret" [];
            ];
        };
        { name = "file_access"; cases = [ case "writable" []; case "read_only" [] ] };
        { name = "baseline"; cases = [ case "head" []; case "index" []; case "commit" [ field "hash" String ] ] };
        { name = "provider_action"; cases = [ case "review_working_tree" [] ] };
        {
          name = "target";
          cases =
            [
              {
                tag = "file";
                constructor = "in_file";
                carries =
                  Fields
                    ( field "path" String,
                      [ field "room" String; field "anchor" String; field "head" String; field "quote" String ] );
              };
              { tag = "widget"; constructor = "on_widget"; carries = Fields (field "widget" (Id "widget"), []) };
              { tag = "node"; constructor = "on_node"; carries = Fields (field "node" String, []) };
            ];
        };
        {
          name = "fault";
          cases =
            [
              case "unknown_kind" [ field "kind" String ];
              case "misshapen" [ field "report" String ];
            ];
        };
        {
          name = "widget_failure";
          cases =
            [
              case "compile_failed" [ field "report" String ];
              case "name_taken" [];
              case "budget_exhausted" [];
              case "crashed" [ field "report" String ];
              case "interpreter_stuck" [ field "report" String ];
              case "too_large" [ field "report" String ];
              case "undeclared" [ field "module_name" String; field "name" String ];
              case "misshaped" [ field "report" String ];
              case "task_failed" [];
              case "calls_exhausted" [];
              case "call_blocked" [];
              case "hole_reached" [];
              case "endless_commands" [];
              case "restless_subscriptions" [];
              case "app_unreadable" [ field "report" String ];
              case "right_missing" [ field "module_name" String; field "right" String ];
              case "integration_off" [ field "module_name" String; field "integration" String ];
              case "integration_failed" [ field "module_name" String; field "integration" String; field "report" String ];
              case "integration_held" [ field "module_name" String; field "integration" String ];
            ];
        };
        {
          name = "configured_model";
          cases =
            [
              case "codex_model" [ field "model" String; field "effort" String ];
              case "claude_model" [ field "model" String ];
              case "anthropic_model" [ field "model" String ];
              case "brand_model" [ field "brand" (Variant "model_brand"); field "model" String ];
              case "openai_model" [ field "base_url" String; field "model" String ];
              case "command_model" [ field "command" String; field "args" (List String) ];
              case "replay_model" [ field "script" String ];
            ];
        };
        { name = "plan_stage"; cases = [ named "todo" "step_todo" []; named "doing" "step_doing" []; named "done" "step_done" [] ] };
        {
          name = "plan_progress";
          cases = [ named "waiting" "step_waiting" []; named "running" "step_running" [ field "since" Float ]; named "finished" "step_finished" [ field "seconds" (Option Float) ] ];
        };
        { name = "groom_seat"; cases = [ named "first" "first_seat" []; named "second" "second_seat" [] ] };
        { name = "groom_draft"; cases = [ named "drafting" "groom_drafting" [ field "step" (Option String) ]; named "drafted" "groom_drafted" [ field "draft" String ] ] };
        {
          name = "groom_stage";
          cases =
            [
              named "offered" "groom_offered" [];
              named "declined" "groom_declined" [];
              named "reading" "groom_reading" [ field "first" (Variant "groom_draft"); field "second" (Variant "groom_draft") ];
              named "comparing" "groom_comparing" [ field "step" (Option String) ];
              named "asking" "groom_asking" [ field "talk" (Record "groom_talk") ];
              named "writing" "groom_writing" [ field "talk" (Record "groom_talk"); field "step" (Option String) ];
              named "ready" "groom_ready" [ field "talk" (Record "groom_talk"); field "task" (Record "groom_task") ];
              named "started" "groom_started" [ field "talk" (Record "groom_talk"); field "task" (Record "groom_task") ];
              named "stopped" "groom_stopped" [];
              named "failed" "groom_failed" [ field "who" (Variant "groom_seat"); field "fault" (Variant "question_fault") ];
            ];
        };
        {
          name = "groom_step";
          cases =
            [
              named "begin" "groom_begin" [];
              named "decline" "groom_decline" [];
              named "answer" "groom_answer" [ field "options" (List Int) ];
              named "decide" "groom_decide" [];
              named "change" "groom_change" [];
              named "start" "groom_start" [];
              named "stop" "groom_stop" [];
            ];
        };
        {
          name = "model_brand";
          cases =
            [
              named "openai" "brand_openai" [];
              named "openrouter" "brand_openrouter" [];
              named "qwen" "brand_qwen" [];
              named "deepseek" "brand_deepseek" [];
              named "gemini" "brand_gemini" [];
            ];
        };
        { name = "model_age"; cases = [ named "current" "current_model" []; named "older" "older_model" [] ] };
        { name = "build_kind"; cases = [ named "development" "development_build" []; named "release" "release_build" [] ] };
        { name = "agent_runs"; cases = [ named "with_key" "runs_with_key" []; named "as_you" "runs_as_you" [ field "program" String ] ] };
        { name = "model_key"; cases = [ case "key_available" []; case "key_required" [] ] };
        {
          name = "model_setup";
          cases =
            [
              case "setup_missing" [ field "path" String ];
              case "setup_unreadable" [ field "report" String ];
              case "provider_missing" [];
              case "provider_unknown" [ field "provider" String ];
              case "command_missing" [];
              case "key_missing" [ field "variable" String ];
              case "setup_untrusted" [];
              case "helpers_need_key" [];
            ];
        };
        { name = "brought_runtime"; cases = [ named "codex" "runtime_codex" []; named "claude_code" "runtime_claude_code" [] ] };
        {
          name = "model_fault";
          cases =
            [
              case "command_exited" [ field "command" String; field "code" Int; field "said" (Option String) ];
              case "command_killed" [ field "command" String; field "signal" Int ];
              case "request_failed" [ field "report" String ];
              case "answer_garbled" [ field "report" String ];
              (* Only in logs written before the provider's failures were read: new ones are the cases below. *)
              case "api_refused" [ field "code" String; field "message" String ];
              case "declined" [ field "category" String ];
              case "usage_limit" [ field "runtime" (Variant "brought_runtime"); field "resets" (Option String) ];
              case "signed_out" [ field "runtime" (Variant "brought_runtime") ];
              (* The program that runs the person's own Claude Code or Codex: not on the machine, or it ended before it answered. *)
              case "runtime_missing" [ field "runtime" (Variant "brought_runtime") ];
              (* The installed program is older than the chosen model asks for. *)
              case "runtime_outdated" [ field "runtime" (Variant "brought_runtime"); field "version" String; field "needed" String ];
              case "runtime_closed" [ field "runtime" (Variant "brought_runtime"); field "version" (Option String); field "code" (Option Int); field "said" (List String) ];
              case "overloaded" [];
              case "provider_failed" [ field "message" (Option String) ];
              case "replay_unmatched" [ field "cue" String ];
              case "replay_exhausted" [ field "cue" String; field "turn" Int ];
              case "replay_for_agents_only" [];
              case "helper_on_plan" [];
            ];
        };
        {
          name = "asker";
          cases =
            [
              { tag = "agent"; constructor = "for_agent"; carries = Value (Id "agent") };
              { tag = "widget"; constructor = "for_widget"; carries = Value (Id "widget") };
              { tag = "review"; constructor = "for_review"; carries = Value (Id "pull") };
              { tag = "teaide"; constructor = "for_teaide"; carries = Bare };
            ];
        };
        {
          name = "consent_call";
          cases =
            [
              case "integration_call" [ field "integration" String; field "tool" String; field "arguments" Json ];
              case "command_call"
                [
                  field "command" String;
                  field "title" String;
                  field "choices" (List String);
                  field "input" (Option String);
                  field "reach" (Variant "call_reach");
                  field "shape" String;
                  field "arguments" Json;
                ];
              case "command_proposal"
                [
                  field "command" String;
                  field "title" String;
                  field "program" String;
                  field "arguments" (List String);
                  field "parameters" (List (Variant "proposed_parameter"));
                  field "reach" (Variant "call_reach");
                  field "seconds" Int;
                  field "entry" String;
                ];
              case "teagent_question" [ field "question" String ];
              case "app_rights"
                [
                  field "app" String;
                  field "title" String;
                  field "version" String;
                  field "author" String;
                  field "standing" (Variant "author_standing");
                  field "reach" (Option (Variant "bar_reach"));
                  field "rights" (List String);
                  field "access" (Option (Record "app_access"));
                ];
              case "toolchain_switch" [ field "switch" String; field "ocaml" String; field "server" String ];
              case "microphone_call" [ field "clip" (Id "clip") ];
              case "app_install"
                [
                  field "app" String;
                  field "title" String;
                  field "version" String;
                  field "author" String;
                  field "seal" (Variant "app_seal");
                  field "source" String;
                  field "step" (Variant "install_step");
                  field "rights" (List String);
                ];
            ];
        };
        { name = "author_standing"; cases = [ named "known" "known_author" []; named "unknown" "unknown_author" [] ] };
        {
          name = "app_seal";
          cases =
            [
              named "verified" "seal_verified" [ field "author" String; field "key" String ];
              named "unknown_author" "seal_unknown" [ field "author" String; field "key" String ];
              named "unsigned" "seal_none" [];
            ];
        };
        { name = "install_step"; cases = [ named "fresh" "fresh_install" []; named "grown" "grown_rights" [ field "from" String ] ] };
        { name = "app_data"; cases = [ named "kept" "data_kept" []; named "deleted" "data_deleted" [] ] };
        {
          name = "store_view";
          cases =
            [
              named "browse" "store_browse" [ field "search" String; field "kind" (Option String) ];
              named "app" "store_app_page" [ field "app" String ];
              named "installed" "store_installed_apps" [];
            ];
        };
        { name = "grant"; cases = [ case "once" []; case "always" []; case "deny" []; named "revoked" "grant_revoked" [] ] };
        {
          name = "shell_grant";
          cases = [ named "programs" "shell_programs" [ field "programs" (List String) ]; named "command" "shell_command" [ field "command" String ] ];
        };
        {
          name = "evidence_scope";
          cases =
            [
              named "this_month" "evidence_this_month" [];
              named "last_month" "evidence_last_month" [];
              named "period" "evidence_period" [ field "from" String; field "until" String ];
              named "change" "evidence_change" [ field "diff" (Id "diff") ];
            ];
        };
        {
          name = "proposed_parameter";
          cases =
            [
              named "choice" "proposed_choice" [ field "name" String; field "words" (List String) ];
              named "word" "proposed_word" [ field "name" String; field "about" String ];
              named "input" "proposed_input" [ field "name" String; field "noun" String ];
            ];
        };
        { name = "call_reach"; cases = [ named "reads" "call_reads" []; named "changes" "call_changes" [] ] };
        { name = "machine_access"; cases = [ named "reads" "machine_reads" []; named "writes" "machine_writes" [] ] };
        { name = "elsewhere"; cases = [ case "machine_form" [ field "choice" String ] ] };
        { name = "side"; cases = [ case "theirs" []; case "ours" [] ] };
        { name = "stop_cause"; cases = [ case "person_stopped" []; case "budget_spent" []; case "core_restarted" [] ] };
        {
          name = "unopened_cause";
          cases =
            [
              named "core_stopped" "core_stopped" [];
              named "core_late" "core_late" [];
              named "daemon_silent" "daemon_silent" [];
              named "project_unknown" "project_unknown" [];
              named "address_unsaid" "address_unsaid" [];
              named "open_failed" "open_failed" [];
            ];
        };
        {
          name = "agent_note";
          cases =
            [
              named "dotted" "note_dotted" [ field "path" String ];
              named "ignored" "note_ignored" [ field "path" String ];
              named "cut" "note_cut" [ field "glob" String; field "why" String ];
            ];
        };
        { name = "token_count"; cases = [ named "reported" "tokens_reported" []; named "estimated" "tokens_estimated" [] ] };
        {
          name = "turn_step";
          cases =
            [
              named "planner" "planner_turn" [];
              named "part" "part_turn" [];
              named "maker" "maker_turn" [];
              named "critic" "critic_turn" [];
              named "arranger" "arranger_turn" [];
              named "question" "question_turn" [];
            ];
        };
        { name = "agent_wait"; cases = [ case "awaiting_model" []; case "awaiting_tool" [ field "tool" String ]; case "own_work" [] ] };
        {
          name = "agent_fault";
          cases =
            [
              case "program_never_compiled" [ field "report" String ];
              case "model_unreachable" [ field "fault" (Variant "model_fault") ];
              case "programs_exhausted" [];
              case "reply_missing" [];
              case "hole_open" [ field "question" String ];
              case "merge_failed" [ field "report" String ];
              case "returned_too_often" [ field "times" Int ];
              case "run_broke" [ field "report" String ];
            ];
        };
        {
          name = "goal_ending";
          cases =
            [
              case "completed" [ field "merged" Int ];
              case "stopped" [];
              case "over_budget" [ field "spent" Int; field "budget" Int; field "over" (Option Int) ];
              case "plan_failed" [];
              case "plan_empty" [];
              case "isolation_failed" [ field "report" String ];
              case "no_work" [ field "reason" String ];
              case "plan_unreadable" [ field "report" String ];
              case "plan_unanswered" [ field "said" String ];
              case "toolchain_missing" [ field "switch" String; field "missing" (List String) ];
            ];
        };
        { name = "workspace_place"; cases = [ case "personal" []; case "shared" [] ] };
        { name = "integration_side"; cases = [ named "demo" "demo_side" []; named "live" "live_side" []; named "off" "off_side" [] ] };
        { name = "workspace_surface"; cases = [ case "widget" []; case "layer" []; case "arrangement" [] ] };
        {
          name = "interjection_source";
          cases = [ named "said" "spoken" []; named "comment" "from_comment" [ field "comment" (Id "comment") ] ];
        };
        {
          name = "audience";
          cases = [ named "speaker" "to_speaker" [ field "by" (Record "steerer") ]; named "everyone" "to_everyone" [ field "by" (Record "steerer") ] ];
        };
        {
          name = "let_in_by";
          cases = [ named "wheel" "by_wheel" [ field "holder" (Record "steerer") ]; named "policy" "by_policy" [] ];
        };
        {
          name = "follow_target";
          cases =
            [
              named "goal" "to_goal" [];
              named "agent" "to_agent" [ field "agent" (Id "agent") ];
              named "handoff" "handed_off" [ field "from" (Id "agent"); field "model" (Option String) ];
            ];
        };
        {
          name = "session_setting";
          cases =
            [
              named "model" "uses_model" [ field "model" (Option String) ];
              named "budget" "spends_up_to" [ field "budget" Int ];
              named "autonomy" "runs_freely" [ field "commands" (List String); field "tools" (List String) ];
              named "place" "lands_in" [ field "place" (Variant "workspace_place") ];
            ];
        };
        {
          name = "session_ref";
          cases = [ named "goal" "goal_session" [ field "goal" (Id "goal") ]; named "thread" "thread_session" [ field "conversation" (Id "conversation") ] ];
        };
        { name = "session_pin"; cases = [ named "pinned" "pinned_session" []; named "unpinned" "unpinned_session" [] ] };
        {
          name = "chat_delivery";
          cases =
            [
              case "after_turn" [];
              case "send_now" [];
              case "send_queued" [ field "number" (Option Int) ];
              case "raise_queued" [ field "number" Int ];
              case "remove_queued" [ field "number" Int ];
            ];
        };
        {
          name = "checkout_head";
          cases =
            [ named "branch" "head_branch" [ field "name" String ]; named "detached" "head_detached" [ field "commit" String ]; named "unversioned" "head_unversioned" [] ];
        };
        { name = "checkout_kind"; cases = [ named "main_folder" "main_folder" []; named "worktree" "linked_worktree" [] ] };
        {
          name = "checkout_owner";
          cases =
            [ named "persons" "persons_checkout" []; named "made_for" "made_for_chat" [ field "chat" (Variant "session_ref"); field "base" String; field "branch" String ] ];
        };
        {
          name = "project_kind";
          cases = [ named "repository" "repository_project" [ field "common" String ]; named "folder" "folder_project" []; named "general" "general_project" [] ];
        };
        {
          name = "waiting_source";
          cases =
            [
              named "sentry" "from_sentry" [];
              named "github" "from_github" [];
              named "linear" "from_linear" [];
              named "grafana" "from_grafana" [];
              named "datadog" "from_datadog" [];
              named "stripe" "from_stripe" [];
            ];
        };
        {
          name = "waiting_kind";
          cases =
            [
              named "sentry.issue" "new_sentry_issue" [];
              named "github.review" "review_requested" [];
              named "github.checks" "checks_failed" [];
              named "github.mention" "mentioned" [];
              named "github.assigned" "assigned_on_github" [];
              named "linear.assigned" "assigned_on_linear" [];
              named "datadog.alert" "monitor_alerting" [];
              named "stripe.failed" "payment_failed" [];
              named "grafana.firing" "alert_firing" [];
            ];
        };
        { name = "chat_mover"; cases = [ named "model" "moved_by_model" []; named "person" "moved_by_person" [] ] };
        {
          name = "subject_kind";
          cases =
            [
              named "file.changed" "subject_file_changed" [];
              named "file.read" "subject_file_read" [];
              named "changes" "subject_changes" [];
              named "link" "subject_link" [];
              named "command.ran" "subject_command_ran" [];
            ];
        };
        {
          name = "chat_subject";
          cases =
            [
              named "file.changed" "file_changed_subject"
                [ field "checkout" String; field "path" String; field "before" String; field "after" String; field "standing" (Variant "change_standing") ];
              named "file.read" "file_read_subject" [ field "checkout" String; field "path" String; field "line" (Option Int) ];
              named "changes" "changes_subject" [ field "chat" (Variant "session_ref") ];
              named "link" "link_subject" [ field "url" String ];
              named "command.ran" "command_ran_subject" [ field "command" String; field "outcome" (Variant "ran_outcome") ];
            ];
        };
        {
          name = "chat_place";
          cases = [ named "inline" "appears_inline" []; named "banner" "appears_banner" []; named "cover" "appears_cover" [ field "seconds" Int ]; named "bar" "appears_in_bar" []; named "above" "appears_above" [] ];
        };
        { name = "bar_reach"; cases = [ named "in_bar_only" "in_bar_only" []; named "above" "above_apps" [] ] };
        { name = "bar_standing"; cases = [ named "in_bar" "in_bar" []; named "out_of_bar" "out_of_bar" [] ] };
        {
          name = "chat_origin";
          cases = [ named "yours" "your_chat" []; named "shared" "your_shared_chat" []; named "theirs" "their_chat" [ field "starter" String ] ];
        };
        { name = "chat_history"; cases = [ named "fresh" "fresh_chat" []; named "spoken" "spoken_chat" [] ] };
        {
          name = "chat_filing";
          cases =
            [
              named "kept" "filing_kept" [];
              named "arrived" "filing_arrived" [ field "from" String; field "from_kind" (Variant "project_kind"); field "by" (Variant "chat_mover") ];
              named "left" "filing_left" [ field "into" String ];
            ];
        };
        { name = "run_reply"; cases = [ named "allowed" "run_allowed" []; named "not_now" "run_not_now" [] ] };
        { name = "private_reading"; cases = [ named "runs" "reading_runs" []; named "opens" "reading_opens" [] ] };
        { name = "github_use"; cases = [ named "reads" "github_reads" []; named "may_change" "github_may_change" [] ] };
        {
          name = "turn_capability";
          cases =
            [
              named "web" "capability_web" [];
              named "browser" "capability_browser" [ field "origin" String ];
              named "projects" "capability_projects" [ field "folder" String ];
              named "server" "capability_server" [ field "server" String; field "tool" String ];
              named "reading" "capability_reading" [ field "reading" (Variant "private_reading") ];
              named "github" "capability_github" [ field "use" (Variant "github_use") ];
              named "calls" "capability_calls" [ field "used" Int; field "next" Int ];
            ];
        };
        {
          name = "capability_reply";
          cases = [ named "once" "capability_once" []; named "always" "capability_always" []; named "not_now" "capability_not_now" [] ];
        };
        {
          name = "capability_asker";
          cases =
            [
              named "agent" "asked_by_agent" [ field "agent" (Id "agent") ];
              named "question" "asked_by_question" [ field "question" (Id "question") ];
              named "room" "asked_by_room" [ field "conversation" (Id "conversation"); field "agent" String; field "name" String ];
            ];
        };
        { name = "new_chat_place"; cases = [ named "general" "new_in_general" []; named "in_project" "new_in_project" [ field "folder" String ] ] };
        {
          name = "place_change";
          cases =
            [
              named "checkout" "change_checkout" [ field "path" String ];
              named "new_worktree" "change_new_worktree" [ field "name" String; field "base" String ];
              named "move" "change_move" [ field "folder" String ];
              named "keep_general" "change_keep_general" [];
            ];
        };
        { name = "worktree_work"; cases = [ named "merged" "work_merged" []; named "discarded" "work_discarded" [] ] };
        { name = "dictation_stage"; cases = [ named "partial" "dictation_partial" []; named "whole" "dictation_whole" [] ] };
        { name = "dictation_missing"; cases = [ named "program" "missing_program" []; named "model" "missing_model" [] ] };
        {
          name = "dictation_step";
          cases =
            [
              named "start" "take_start" [];
              named "chunk" "take_chunk" [ field "number" Int; field "pcm" String ];
              named "finish" "take_finish" [ field "chunks" Int ];
              named "cancel" "take_cancel" [];
            ];
        };
        {
          name = "clip_change";
          cases =
            [
              named "started" "clip_started" [];
              named "stopping" "clip_stopping" [];
              named "saved" "clip_saved" [ field "milliseconds" Int ];
              named "failed" "clip_failed" [ field "report" String ];
              named "deleted" "clip_deleted" [];
            ];
        };
        {
          name = "dictation_offer";
          cases =
            [
              named "cloud" "offer_cloud" [];
              named "on_device" "offer_on_device" [];
              named "nothing" "offer_nothing" [ field "missing" (Variant "dictation_missing") ];
            ];
        };
        {
          name = "dictation_setting";
          cases =
            [
              named "cloud" "dictation_cloud" [ field "base_url" String; field "model" String; field "key" (Variant "model_key") ];
              named "on_device" "dictation_on_device" [];
            ];
        };
        {
          name = "place_refusal";
          cases =
            [
              named "unknown_checkout" "unknown_checkout" [ field "path" String ];
              named "goal_stays" "goal_stays" [];
              named "not_filed_by_model" "not_filed_by_model" [];
              named "bad_branch" "bad_branch_name" [ field "name" String ];
              named "git_failed" "place_git_failed" [ field "report" String ];
              named "persons_worktree" "persons_worktree" [];
              named "work_open" "work_open" [];
              named "has_changes" "has_changes" [ field "files" Int ];
              named "unknown_folder" "unknown_folder" [ field "path" String ];
              named "unwritable" "places_unwritable" [ field "path" String; field "report" String ];
            ];
        };
        {
          name = "chat_state";
          cases =
            [
              named "needs_you" "chat_needs_you" [ field "decision" (Id "decision"); field "question" String; field "options" (List String); field "command" (Option String) ];
              named "needs_run" "chat_needs_run" [ field "ask" (Id "decision"); field "commands" (List String); field "folder" String ];
              named "needs_capability" "chat_needs_capability" [ field "ask" (Id "decision"); field "capability" (Variant "turn_capability"); field "why" String; field "asker" (Option String); field "command" (Option String) ];
              named "needs_consent" "chat_needs_consent" [ field "consent" (Id "consent"); field "question" (Id "question"); field "since" Float ];
              named "working" "chat_working" [ field "step" (Option String); field "question" (Option (Id "question")); field "goal" (Option (Id "goal")); field "since" (Option Float) ];
              named "done" "chat_done" [];
              named "failed" "chat_failed" [];
              named "idle" "chat_idle" [];
            ];
        };
        {
          name = "helper_standing";
          cases =
            [
              named "works" "helper_works" [ field "doing" String ];
              named "answered" "helper_answered" [ field "text" String ];
              named "failed" "helper_failed" [ field "fault" (Variant "question_fault") ];
            ];
        };
        {
          name = "chat_entry";
          cases =
            [
              named "said" "chat_said" [ field "text" String; field "attachments" (Option (List (Record "chat_attachment"))); field "by" (Option (Record "steerer")) ];
              named "answered" "chat_answered" [ field "text" String; field "worked" (Option Float) ];
              named "asked" "chat_asked" [ field "question" String; field "command" (Option String) ];
              named "acted" "chat_acted" [ field "action" (Variant "chat_action") ];
              named "activity" "chat_activity" [ field "steps" (List String) ];
              named "plan" "chat_plan" [ field "steps" (List (Record "plan_line")) ];
              named "helped" "chat_helped" [ field "helpers" (List (Record "chat_helper")) ];
              named "groomed" "chat_groomed" [ field "groom" (Record "groom") ];
              named "unanswered" "chat_unanswered" [ field "fault" (Variant "question_fault") ];
              named "failed" "chat_failed_reply" [ field "reason" String; field "report" (Option String) ];
              named "paused" "chat_paused" [ field "goal" (Id "goal"); field "spent" Int; field "budget" Int; field "next" Int ];
              named "workspaces" "chat_workspaces" [ field "project" String; field "choices" (List (Record "workspace_choice")); field "direct" (Option String) ];
              named "edited" "chat_edited" [ field "diff" (Id "diff") ];
              named "made" "chat_made" [ field "widget" (Id "widget"); field "title" (Option String) ];
              named "widget_running" "chat_widget_running" [ field "question" (Id "question"); field "widget" (Id "widget"); field "title" String ];
              named "widget_undone" "chat_widget_undone" [ field "text" String ];
              named "offered" "chat_offered" [ field "text" String ];
              named "moved" "chat_moved_line" [ field "into" String; field "kind" (Variant "project_kind"); field "by" (Variant "chat_mover") ];
              named "agent_said" "chat_agent_said" [ field "agent" String; field "answering" (Option (Variant "room_party")); field "text" String ];
              named "agent_acted" "chat_agent_acted" [ field "agent" String; field "answering" (Option (Variant "room_party")); field "action" (Variant "chat_action") ];
              named "agent_edited" "chat_agent_edited" [ field "agent" String; field "answering" (Option (Variant "room_party")); field "path" String; field "added" Int; field "removed" Int ];
              named "gave" "chat_gave" [ field "by" (Record "steerer"); field "task" Int; field "agent" String; field "before" (Option Int); field "lease" Int ];
              named "planned" "chat_planned" [];
              named "checkpoint" "chat_checkpoint"
                [
                  field "agent" String;
                  field "number" Int;
                  field "commit" String;
                  field "files" Int;
                  field "turn" Int;
                  field "outcome" (Variant "checkpoint_outcome");
                  field "git" (List String);
                ];
            ];
        };
        {
          name = "brought_running";
          cases = [ named "asks_me" "running_asks_me" []; named "asks_its_owner" "running_asks_its_owner" []; named "allowed_in_lane" "running_allowed_in_lane" [] ];
        };
        { name = "project_skills"; cases = [ named "on" "project_skills_on" []; named "off" "project_skills_off" [] ] };
        { name = "own_skills"; cases = [ named "allowed" "own_skills_allowed" []; named "not_here" "own_skills_not_here" [] ] };
        { name = "room_agents"; cases = [ named "room_agent_only" "room_agent_only" []; named "bring_own" "bring_own" [ field "rules" (Record "brought_rules") ] ] };
        { name = "brought_sight"; cases = [ named "this_chat" "sight_this_chat" []; named "every_chat" "sight_every_chat" [] ] };
        {
          name = "brought_requests";
          cases = [ named "ask_me" "requests_ask_me" []; named "allowed" "requests_allowed" []; named "not_taken" "requests_not_taken" [] ];
        };
        {
          name = "brought_skills";
          cases = [ named "used_not_shown" "skills_used_not_shown" []; named "shared" "skills_shared" []; named "off" "skills_off" [] ];
        };
        {
          name = "brought_joining";
          cases = [ named "summary" "joining_summary" []; named "whole_chat" "joining_whole_chat" []; named "from_now" "joining_from_now" [] ];
        };
        { name = "owner_about"; cases = [ named "running" "about_running" [ field "command" String ]; named "request" "about_request" [ field "from" String; field "text" String ] ] };
        { name = "owner_answer"; cases = [ named "yes" "owner_yes" []; named "no" "owner_no" []; named "always" "owner_always" [] ] };
        { name = "brought_state"; cases = [ named "working" "brought_working" []; named "paused" "brought_paused" [] ] };
        {
          name = "brought_backing";
          cases =
            [
              named "claude_plan" "backing_claude_plan" [];
              named "chatgpt_plan" "backing_chatgpt_plan" [];
              named "program_plan" "backing_program_plan" [];
              named "api_key" "backing_api_key" [];
            ];
        };
        {
          name = "room_role";
          cases = [ named "builder" "room_builder" []; named "answerer" "room_answerer" []; named "reviewer" "room_reviewer" []; named "tester" "room_tester" [] ];
        };
        {
          name = "room_claim";
          cases = [ named "open" "claim_open" []; named "held" "claim_held" [ field "agent" String; field "holds" (List String); field "lease" Int ] ];
        };
        {
          name = "room_party";
          cases = [ named "person" "party_person" [ field "by" (Record "steerer") ]; named "agent" "party_agent" [ field "agent" String ] ];
        };
        {
          name = "checkpoint_outcome";
          cases =
            [
              named "merged" "checkpoint_merged" [ field "head" String; field "definitions" (List (Record "room_definition")); field "rebased" (List String) ];
              named "conflicted" "checkpoint_conflicted" [ field "files" (List String) ];
              named "claimed" "checkpoint_claimed" [ field "held" (List String); field "by" String; field "lease" Int ];
            ];
        };
        {
          name = "ran_outcome";
          cases = [ named "done" "ran_done" [ field "seconds" Float ]; named "failed" "ran_failed" [ field "code" Int ]; named "skipped" "ran_skipped" [ field "seconds" Float ] ];
        };
        {
          name = "call_outcome";
          cases = [ named "answered" "call_answered" []; named "failed" "call_failed" [] ];
        };
        {
          name = "command_pulse";
          cases = [ named "working" "command_working" []; named "unseen" "command_unseen" []; named "idle" "command_idle" [ field "seconds" Float ]; named "over" "command_over" [] ];
        };
        {
          name = "chat_action";
          cases =
            [
              named "read" "action_read" [ field "path" String; field "lines" (Option Int) ];
              named "searched" "action_searched" [ field "pattern" String; field "matches" Int ];
              named "ran" "action_ran" [ field "command" String; field "why" (Option String); field "outcome" (Variant "ran_outcome"); field "output" String ];
              named "looked" "action_looked" [ field "name" String; field "within" (List String); field "found" (List String) ];
              named "listed" "action_listed" [ field "path" String; field "folders" Int ];
              named "cloned" "action_cloned" [ field "url" String; field "folder" String ];
              named "opened" "action_opened" [ field "folder" String ];
              named "worktree_made" "action_worktree_made" [ field "branch" String; field "base" String; field "path" String ];
              named "model_switched" "action_model_switched" [ field "model" String ];
              named "called" "action_called" [ field "call" String; field "outcome" (Variant "call_outcome"); field "output" String ];
              named "failed" "action_failed" [ field "why" String; field "unwritten" (List String); field "output" (Option String) ];
              named "calls_spent" "action_calls_spent" [ field "unwritten" (List String) ];
              named "kept" "action_kept" [ field "command" String; field "first" String; field "files" (List String) ];
              named "web_searched" "action_web_searched" [ field "query" String; field "results" Int; field "output" String ];
              named "web_read" "action_web_read" [ field "url" String; field "words" Int; field "output" String ];
              named "browsed" "action_browsed" [ field "step" String; field "url" String; field "output" String ];
              named "served" "action_served" [ field "name" String; field "command" String; field "url" (Option String) ];
              named "changes_shown" "action_changes_shown" [];
              named "pull_opened" "action_pull_opened" [ field "pull" (Record "pulled") ];
              named "review_suggested" "action_review_suggested" [];
            ];
        };
        {
          name = "dock_side";
          cases = [ named "left" "left_dock" []; named "right" "right_dock" []; named "bottom" "bottom_dock" []; named "code" "code_dock" [] ];
        };
        {
          name = "arrangement_op";
          cases =
            [
              named "place" "place_view" [ field "view" String; field "dock" (Variant "dock_side"); field "layout" (Option String) ];
              named "show" "show_dock" [ field "dock" (Variant "dock_side"); field "layout" (Option String) ];
              named "hide" "hide_dock" [ field "dock" (Variant "dock_side"); field "layout" (Option String) ];
              named "switch" "switch_layout" [ field "layout" String ];
              named "save" "save_layout" [ field "name" String; field "from" (Option String) ];
              named "delete" "delete_layout" [ field "name" String ];
              named "list" "list_layouts" [];
              named "workspace" "switch_workspace" [ field "pack" String ];
              named "open" "open_object" [ field "ref" String ];
            ];
        };
        {
          name = "goal_target";
          cases =
            [
              case "workspace" [ field "place" (Variant "workspace_place"); field "surface" (Variant "workspace_surface") ];
              case "project" [];
            ];
        };
        { name = "routing"; cases = [ case "hints" []; case "planner" []; case "person" [] ] };
        { name = "widget_aim"; cases = [ named "new" "aims_new" []; named "change" "aims_change" [ field "widget" (Id "widget") ] ] };
        { name = "aimed_by"; cases = [ named "words" "aimed_by_words" []; named "model" "aimed_by_model" [] ] };
        { name = "agent_role"; cases = [ named "widget_maker" "widget_maker" [] ] };
        { name = "unshown"; cases = [ named "binary" "unshown_binary" []; named "too_large" "unshown_too_large" [] ] };
        {
          name = "set_aside";
          cases =
            [
              named "too_large" "set_aside_too_large" [];
              named "not_utf8" "set_aside_not_utf8" [];
              named "not_json" "set_aside_not_json" [ field "report" String ];
              named "not_event" "set_aside_not_event" [ field "report" String ];
            ];
        };
        {
          name = "problem";
          cases =
            [
              case "command_not_json" [ field "report" String ];
              case "command_unreadable" [ field "fault" (Variant "fault") ];
              case "frame_unsendable" [ field "kind" String; field "seq" (Option Int); field "bytes" Int ];
              case "router_not_connected" [];
              case "diff_not_found" [ field "diff" (Id "diff") ];
              case "diff_settled" [ field "diff" (Id "diff") ];
              case "diff_outdated" [ field "diff" (Id "diff"); field "path" String ];
              case "diff_file_unknown" [ field "diff" (Id "diff"); field "file" String ];
              case "diff_file_decided" [ field "diff" (Id "diff"); field "file" String ];
              case "diff_on_disk" [ field "diff" (Id "diff") ];
              case "discard_outdated" [ field "diff" (Id "diff"); field "path" String ];
              case "decision_not_found" [ field "decision" (Id "decision") ];
              case "decision_settled" [ field "decision" (Id "decision") ];
              case "path_outside" [ field "path" String ];
              case "file_missing" [ field "path" String ];
              case "file_binary" [ field "path" String ];
              case "file_too_large" [ field "path" String; field "size" Int ];
              case "file_changed" [ field "path" String ];
              case "checkout_gone" [ field "path" String ];
              case "no_changes" [ field "path" String ];
              case "stale_lease" [ field "task" Int; field "seen" Int; field "current" Int ];
              case "room_not_found" [ field "conversation" (Id "conversation") ];
              case "room_task_not_found" [ field "task" Int ];
              case "room_task_held" [ field "task" Int; field "agent" String ];
              case "room_task_untitled" [];
              case "room_agent_unknown" [ field "agent" String ];
              case "room_not_a_builder" [ field "agent" String ];
              case "room_roles_not_yours" [ field "agent" String; field "owner" String ];
              case "room_owner_only" [];
              case "room_bring_refused" [ field "report" String ];
              case "plan_owner_only" [ field "report" String ];
              case "heard_unanswered" [ field "report" String ];
              case "room_hops_spent" [ field "hops" Int ];
              case "widget_rejected_event" [ field "widget" (Id "widget"); field "failure" (Variant "widget_failure") ];
              case "widget_path_unreadable" [ field "widget" (Id "widget") ];
              case "widget_not_running" [ field "widget" (Id "widget") ];
              case "integration_unknown" [ field "integration" String ];
              case "integration_unavailable" [ field "integration" String ];
              case "folder_untrusted" [ field "integration" String ];
              case "integration_needs_login" [ field "integration" String; field "url" String ];
              case "integration_needs_secrets" [ field "integration" String; field "variables" (List String) ];
              case "secret_refused" [ field "integration" String; field "variable" String; field "report" String ];
              case "integration_unchanged" [ field "integration" String; field "report" String ];
              case "widget_unrestorable" [ field "widget" (Id "widget"); field "report" String ];
              case "tool_failed" [ field "integration" String; field "tool" String; field "report" String ];
              case "model_not_configured" [ field "setup" (Variant "model_setup") ];
              case "model_failed" [ field "fault" (Variant "model_fault") ];
              case "model_sent_no_module" [ field "attempts" Int ];
              case "widget_unanswered" [ field "widget" (Id "widget"); field "seconds" Int ];
              case "widget_build_failed"
                [ field "widget" (Id "widget"); field "attempts" Int; field "failure" (Variant "widget_failure") ];
              case "widget_name_invalid" [ field "name" String ];
              case "widget_name_reserved" [ field "name" String ];
              case "widget_exists" [ field "widget" (Id "widget") ];
              case "widget_unwritable" [ field "widget" (Id "widget") ];
              case "tool_unknown" [ field "integration" String; field "tool" String ];
              case "source_unknown" [ field "source" String ];
              case "wrong_channel" [ field "kind" String ];
              case "comment_empty" [];
              case "comment_too_long" [ field "length" Int ];
              case "thread_not_found" [ field "thread" (Id "comment") ];
              case "thread_closed" [ field "thread" (Id "comment") ];
              case "room_invalid" [ field "room" String ];
              case "target_invalid" [ field "target" String ];
              case "name_empty" [];
              case "name_too_long" [ field "name" String ];
              case "name_not_text" [ field "name" String ];
              case "owner_only" [];
              case "trust_unsaved" [ field "path" String; field "report" String ];
              case "pairing_code_unknown" [];
              case "pairing_code_used" [];
              case "pairing_code_expired" [];
              case "pairing_locked" [];
              case "pairing_unsaved" [ field "report" String ];
              case "device_unpaired" [];
              case "credential_revoked" [ field "device" (Id "device") ];
              case "device_unknown" [ field "device" (Id "device") ];
              case "device_only" [];
              case "wifi_unavailable" [ field "report" String ];
              case "wifi_unsaved" [ field "path" String; field "report" String ];
              case "cloud_unconfigured" [];
              case "cloud_local_off" [];
              case "cloud_provider_off" [ field "provider" String ];
              case "cloud_no_sso" [ field "domain" String ];
              case "cloud_email_invalid" [ field "email" String ];
              case "cloud_not_signing_in" [];
              case "cloud_signed_out" [];
              case "cloud_unreachable" [ field "report" String ];
              case "cloud_refused" [ field "code" String ];
              case "company_domain_taken" [];
              case "company_not_at_work" [];
              case "company_sign_in_again" [];
              case "cloud_device_unknown" [ field "device" String ];
              case "push_subscription_refused" [ field "refusal" (Variant "subscription_refusal") ];
              case "push_unavailable" [ field "report" String ];
              case "push_failed" [ field "device" (Id "device"); field "report" String ];
              case "version_conflict" [ field "path" String; field "version" String ];
              case "view_failed" [ field "call" String; field "failure" (Variant "widget_failure") ];
              case "consent_not_found" [ field "consent" (Id "consent") ];
              case "consent_settled" [ field "consent" (Id "consent") ];
              case "conflict_not_found" [ field "diff" (Id "diff") ];
              case "conflict_settled" [ field "diff" (Id "diff") ];
              case "goal_not_running" [ field "goal" (Id "goal") ];
              case "goal_not_found" [ field "goal" (Id "goal") ];
              case "goal_still_running" [ field "goal" (Id "goal") ];
              case "goal_not_spent" [ field "goal" (Id "goal") ];
              case "budget_below_spent" [ field "goal" (Id "goal"); field "spent" Int; field "budget" Int ];
              case "agent_not_running" [ field "agent" (Id "agent") ];
              case "agent_not_retryable" [ field "agent" (Id "agent") ];
              case "nothing_to_rewind" [ field "goal" (Id "goal") ];
              case "nothing_to_undo" [ field "goal" (Id "goal") ];
              case "setting_refused" [ field "goal" (Id "goal"); field "report" String ];
              case "agent_not_found" [ field "agent" (Id "agent") ];
              case "not_at_wheel" [ field "goal" (Id "goal"); field "holder" (Option (Record "steerer")) ];
              case "interjection_not_found" [ field "interjection" (Id "interjection") ];
              case "interjection_settled" [ field "interjection" (Id "interjection") ];
              case "comment_not_found" [ field "comment" (Id "comment") ];
              case "comment_instructed" [ field "comment" (Id "comment") ];
              case "not_a_steerer" [ field "person" String ];
              case "conversation_not_found" [ field "conversation" (Id "conversation") ];
              case "conversation_gone" [ field "conversation" (Id "conversation") ];
              case "turn_not_found" [ field "conversation" (Id "conversation"); field "turn" String ];
              case "turn_empty" [];
              case "chat_place_refused" [ field "refusal" (Variant "place_refusal"); field "report" String ];
              case "dictation_unavailable" [ field "missing" (Variant "dictation_missing") ];
              case "dictation_failed" [ field "report" String ];
              case "clip_refused" [ field "clip" (Id "clip"); field "report" String ];
              case "relay_refused" [ field "project" String; field "report" String ];
              case "project_unopened" [ field "key" String; field "project" String; field "cause" (Variant "unopened_cause"); field "report" String ];
              case "turn_too_long" [ field "length" Int ];
              case "attachment_refused" [ field "name" String; field "report" String ];
              case "correction_refused" [ field "report" String ];
              case "command_not_running" [ field "command" String ];
              case "question_not_running" [ field "question" (Id "question") ];
              case "provider_action_unavailable" [ field "action" (Variant "provider_action") ];
              case "title_empty" [];
              case "title_too_long" [ field "length" Int ];
              case "context_refused" [ field "error" Json ];
              case "secret_left" [ field "conversation" (Id "conversation"); field "shape" String ];
              case "threads_unwritable" [ field "path" String; field "report" String ];
              case "settings_unwritable" [ field "path" String; field "report" String ];
              case "layout_unreadable" [ field "report" String ];
              case "layout_unsaved" [ field "path" String; field "report" String ];
              case "proposal_not_found" [ field "proposal" (Id "proposal") ];
              case "proposal_settled" [ field "proposal" (Id "proposal") ];
              case "layer_unwritten" [ field "path" String; field "report" String ];
              case "pull_not_found" [ field "pull" (Id "pull") ];
              case "pull_settled" [ field "pull" (Id "pull") ];
              case "pull_declined" [ field "pull" (Id "pull") ];
              case "pull_note_empty" [ field "pull" (Id "pull") ];
              case "review_missing" [];
              case "review_empty" [];
              case "review_unsent" [ field "report" String ];
              case "remark_empty" [];
              case "remark_settled" [];
              case "remark_misplaced" [ field "path" String; field "line" Int ];
              case "pull_unwritten" [ field "pull" (Id "pull"); field "report" String ];
              case "access_not_found" [ field "access" (Id "access") ];
              case "access_settled" [ field "access" (Id "access") ];
              case "not_an_approver" [ field "capability" String ];
              case "access_unwritten" [ field "path" String; field "report" String ];
              case "not_permitted" [ field "right" String; field "role" (Variant "team_role") ];
              case "already_ruled" [ field "item" (Variant "review_item") ];
              case "github_not_connected" [ field "person" String ];
              case "github_token_empty" [];
              case "secret_unsaved" [ field "report" String ];
              case "invite_unknown" [ field "invite" String ];
              case "invite_role_unknown" [ field "role" String ];
              case "invite_role_above" [ field "role" (Variant "team_role"); field "inviter" (Variant "team_role") ];
              case "invite_chat_unknown" [ field "chat" String ];
              case "invite_unreachable" [];
              case "invite_company_only" [];
              case "invite_no_company" [];
              case "outside_chat" [ field "beyond" (Variant "beyond_chat") ];
              case "hidden_from_guests" [ field "path" String ];
              case "admission_ended" [];
              case "roster_unwritten" [ field "path" String; field "report" String ];
              case "evidence_unexported" [ field "report" String ];
              case "store_failed" [ field "report" String ];
            ];
        };
        {
          name = "info";
          cases =
            [
              case "edit_staged" [ field "diff" (Id "diff"); field "path" String ];
              case "folder_trusted" [];
              case "opened_externally" [ field "path" String ];
              case "goal_started" [ field "goal" (Id "goal") ];
              case "widget_created" [ field "widget" (Id "widget") ];
              case "push_sent" [ field "device" (Id "device") ];
              case "ruling_written" [ field "pull" (Id "pull") ];
              case "ruling_recorded" [ field "item" (Variant "review_item"); field "standing" (Variant "review_standing") ];
              case "github_saved" [ field "login" String ];
              case "secret_kept" [ field "integration" String; field "variable" String ];
              case "integration_used" [ field "integration" String; field "use" (Variant "integration_side") ];
              case "widget_restored" [ field "widget" (Id "widget"); field "path" String ];
              case "evidence_exported"
                [ field "html" String; field "json" String; field "changes" Int; field "independent" Int; field "exceptions" Int ];
              case "store_opened" [ field "view" (Variant "store_view"); field "said" String ];
              case "media_loaded" [ field "widget" (Id "widget"); field "address" String ];
            ];
        };
        {
          name = "fit";
          cases = [ case "whole" []; case "clipped" [ field "kept" Int; field "total" Int ]; case "left_out" [] ];
        };
        {
          name = "context_source";
          cases =
            [
              named "file" "of_file" [ field "path" String ];
              named "lines" "of_lines" [ field "path" String; field "first" Int; field "last" Int ];
              named "selection" "of_selection" [ field "path" String; field "first" Int; field "last" Int ];
              named "symbol" "of_symbol" [ field "name" String; field "path" String; field "line" Int ];
              named "terminal" "of_terminal" [ field "terminal" String ];
              named "output" "of_output" [ field "terminal" String ];
              named "commit" "of_commit" [ field "hash" String ];
              named "diff" "of_diff" [ field "path" String ];
              named "problem" "of_problem" [ field "path" String; field "line" Int; field "message" String ];
              named "url" "of_url" [ field "url" String ];
              named "result" "of_tool" [ field "integration" String; field "tool" String ];
              named "goal" "of_goal" [ field "goal" (Id "goal") ];
              named "conversation" "of_conversation" [ field "conversation" (Id "conversation") ];
              named "attachment" "of_attachment" [ field "file" String; field "name" String; field "media" String; field "item" (Option (Record "waiting_item")) ];
            ];
        };
        {
          name = "rule_scope";
          cases =
            [
              named "always" "applies_always" [];
              named "within" "applies_within" [ field "directory" String ];
              named "globs" "applies_to_globs" [ field "globs" (List String) ];
              named "on_request" "applies_on_request" [ field "description" String ];
            ];
        };
        {
          name = "rule_reason";
          cases =
            [
              named "always" "because_always" [];
              named "inside" "because_inside" [ field "path" String; field "directory" String ];
              named "touches" "because_touches" [ field "path" String; field "glob" String ];
              named "listed" "because_listed" [];
            ];
        };
        {
          name = "question_fault";
          cases =
            [
              named "program_never_compiled" "ask_never_compiled" [ field "report" String ];
              named "model_unreachable" "ask_unreachable" [ field "fault" (Variant "model_fault") ];
              named "programs_exhausted" "ask_exhausted" [];
              named "reply_missing" "ask_unanswered" [];
              named "hole_open" "ask_hole_open" [ field "question" String ];
              named "stopped" "ask_stopped" [ field "cause" (Variant "stop_cause") ];
              named "crashed" "ask_crashed" [ field "reason" String ];
              named "not_started" "ask_not_started" [ field "report" String ];
              named "not_opened" "ask_not_opened" [ field "project" String; field "cause" (Variant "unopened_cause"); field "report" String ];
            ];
        };
        {
          name = "notice_kind";
          cases =
            [
              named "question" "about_question" [];
              named "consent" "about_consent" [];
              named "diff" "about_diff" [];
              named "conflict" "about_conflict" [];
              named "finished" "about_finish" [];
              named "failed" "about_failure" [];
              named "goal_ended" "about_goal_end" [];
              named "answered" "about_answer" [];
            ];
        };
        { name = "notify"; cases = [ named "on" "notify_on" []; named "off" "notify_off" [] ] };
        { name = "command_mode"; cases = [ named "goal" "goal_mode" []; named "ask" "ask_mode" [] ] };
        {
          name = "viewer_setting";
          cases =
            [
              named "notify" "set_notify" [ field "kind" (Variant "notice_kind"); field "choice" (Variant "notify") ];
              named "mode" "set_mode" [ field "mode" (Variant "command_mode") ];
              named "seen" "set_seen" [ field "seq" Int ];
            ];
        };
        { name = "layout_fold"; cases = [ named "open" "pane_open" []; named "shut" "pane_shut" [] ] };
        { name = "visibility"; cases = [ case "shown" []; case "hidden" [] ] };
        { name = "press"; cases = [ named "down" "press_down" []; named "up" "press_up" []; named "move" "press_move" [] ] };
        { name = "widget_shape"; cases = [ named "screen" "screen_shape" [ field "title" String ]; named "card" "card_shape" [] ] };
        { name = "widget_part"; cases = [ named "terminal" "holds_terminal" []; named "find_in_files" "finds_in_files" []; named "embed" "embeds" [] ] };
        { name = "device_form"; cases = [ named "desktop" "desktop_form" []; named "tablet" "tablet_form" []; named "phone" "phone_form" [] ] };
        {
          name = "frame_pane";
          cases = [ named "left" "left_pane" []; named "right" "right_pane" []; named "bottom" "bottom_pane" []; named "editors" "editors_pane" [] ];
        };
        {
          name = "layout_place";
          cases =
            [
              named "stacked" "placed_in_stack" [ field "stack" String; field "index" Int ];
              named "floating" "placed_floating" [ field "x" Int; field "y" Int; field "width" Int; field "height" Int ];
            ];
        };
        { name = "tiler"; cases = [ named "dwindle" "tiled_dwindle" []; named "master" "tiled_master" []; named "even" "tiled_even" [] ] };
        { name = "tile_axis"; cases = [ named "across" "tiles_across" []; named "down" "tiles_down" [] ] };
        { name = "tile_zoom"; cases = [ named "tiled" "tiles_laid" []; named "monocle" "tiles_monocle" [] ] };
        {
          name = "tile_size";
          cases = [ named "small" "tile_small" []; named "medium" "tile_medium" []; named "wide" "tile_wide" []; named "large" "tile_large" [] ];
        };
        { name = "file_ruling"; cases = [ named "accept" "file_accept" []; named "discard" "file_discard" [] ] };
        {
          name = "edits_choice";
          cases = [ named "review_each" "edits_review_each" []; named "trust_chat" "edits_trust_chat" []; named "trust_all" "edits_trust_all" [] ];
        };
        {
          name = "edits_review";
          cases =
            [
              named "asked" "edits_asked" [];
              named "file_by_file" "edits_file_by_file" [];
              named "trusted_chat" "edits_trusted_chat" [];
              named "trusted_all" "edits_trusted_all" [];
            ];
        };
        {
          name = "pull_checks";
          cases = [ named "none" "checks_none" []; named "pass" "checks_pass" []; named "running" "checks_running" []; named "fail" "checks_fail" [ field "count" Int ] ];
        };
        { name = "pull_line"; cases = [ named "old" "old_line" [ field "line" Int ]; named "new" "new_line" [ field "line" Int ] ] };
        { name = "remark_author"; cases = [ named "person" "remark_by_person" []; named "model" "remark_by_model" [ field "name" String ] ] };
        { name = "remark_standing"; cases = [ named "unsent" "remark_unsent" []; named "sent" "remark_sent" [] ] };
        {
          name = "review_answer";
          cases = [ named "comment" "review_comment" []; named "approve" "review_approve" []; named "ask_changes" "review_changes" [] ];
        };
        {
          name = "sending";
          cases = [ named "drafted" "review_drafted" []; named "sent" "review_sent" [ field "answer" (Variant "review_answer"); field "url" String ] ];
        };
        { name = "tree_entry_kind"; cases = [ named "file" "tree_file" []; named "folder" "tree_folder" [] ] };
        { name = "change_status"; cases = [ named "added" "change_added" []; named "modified" "change_modified" []; named "deleted" "change_deleted" [] ] };
        {
          name = "change_standing";
          cases = [ named "undecided" "change_undecided" []; named "accepted" "change_accepted" []; named "discarded" "change_discarded" []; named "uncommitted" "change_uncommitted" []; named "pulled" "change_pulled" [] ];
        };
        { name = "viewed_mark"; cases = [ named "viewed" "file_viewed" []; named "unviewed" "file_unviewed" [] ] };
        {
          name = "layout_change";
          cases =
            [
              named "resized" "layout_resized" [ field "split" String; field "sizes" (List (Record "pane_size")) ];
              named "folded" "layout_folded" [ field "pane" String; field "fold" (Variant "layout_fold") ];
              named "picked" "layout_picked" [ field "host" String; field "item" String ];
              named "arranged" "layout_arranged" [ field "groups" (List (Record "tab_group")); field "focused" Int ];
              named "marked" "layout_marked" [ field "review" String; field "file" String; field "mark" (Variant "viewed_mark") ];
              named "placed" "layout_placed" [ field "view" String; field "place" (Variant "layout_place") ];
              named "unplaced" "layout_unplaced" [ field "view" String ];
              named "maximized" "layout_maximized" [ field "pane" (Variant "frame_pane") ];
              named "tiled" "layout_tiled" [ field "spaces" (List (Record "tile_space")); field "current" Int ];
              named "start" "layout_start" [ field "groups" (List (Record "start_group")) ];
              named "home" "layout_home" [ field "hidden" (List String); field "added" (List (Record "start_tile")) ];
              named "restored" "layout_restored" [];
              named "reset" "layout_reset" [];
            ];
        };
        {
          name = "conversation_setting";
          cases =
            [
              named "title" "set_title" [ field "title" String ];
              named "pin" "set_pinned" [];
              named "unpin" "set_unpinned" [];
              named "archive" "set_archived" [];
              named "restore" "set_restored" [];
              named "share" "set_shared" [];
              named "unshare" "set_private" [];
              named "delete" "set_deleted" [];
            ];
        };
        {
          name = "firing";
          cases = [ case "started" [ field "goal" (Id "goal") ]; case "refused" [ field "problem" (Variant "problem") ] ];
        };
        {
          name = "layer_scope";
          cases =
            [
              named "starter" "starter_scope" [];
              named "org" "org_scope" [];
              named "team" "team_scope" [ field "name" String ];
              named "role" "role_scope" [ field "name" String ];
              named "project" "project_scope" [];
              named "person" "person_scope" [];
              named "person_here" "person_here_scope" [];
            ];
        };
        { name = "stack_mode"; cases = [ named "full" "full_stack" []; named "safe" "safe_stack" [] ] };
        {
          name = "layer_failure";
          cases =
            [
              named "broken" "layer_broken" [ field "failure" (Variant "widget_failure") ];
              named "binds_system_key" "layer_binds_system_key" [ field "chord" String ];
              named "not_a_desktop" "layer_not_a_desktop" [ field "report" String ];
            ];
        };
        {
          name = "fallback";
          cases =
            [ named "last_good" "to_last_good" []; named "prefix" "to_prefix" [] ];
        };
        {
          name = "desktop_part";
          cases =
            [
              named "status_item" "part_status" [];
              named "view" "part_view" [];
              named "layout" "part_layout" [];
              named "command" "part_command" [];
              named "binding" "part_binding" [];
              named "header_item" "part_header" [];
              named "rule" "part_rule" [];
            ];
        };
        {
          name = "layer_change";
          cases =
            [
              named "adds" "change_adds" [ field "part" (Variant "desktop_part"); field "name" String ];
              named "removes" "change_removes" [ field "part" (Variant "desktop_part"); field "name" String ];
              named "alters" "change_alters" [ field "part" (Variant "desktop_part"); field "name" String ];
            ];
        };
        {
          name = "vendor";
          cases =
            [ case "claude_code" []; case "codex" []; case "cursor" []; case "copilot" []; case "devin" []; case "other_bot" []; case "human" [] ];
        };
        {
          name = "signal";
          cases =
            [
              named "author" "by_author" [ field "login" String ];
              named "trailer" "by_trailer" [ field "trailer" String ];
              named "marker" "by_marker" [ field "marker" String ];
              named "check" "by_check" [ field "app" String ];
              named "label" "by_label" [ field "label" String ];
              named "branch" "by_branch" [ field "branch" String ];
            ];
        };
        {
          name = "check_state";
          cases = [ named "passed" "check_passed" []; named "failed" "check_failed" []; named "pending" "check_pending" []; named "neutral" "check_neutral" [] ];
        };
        {
          name = "file_change";
          cases =
            [ named "added" "file_added" []; named "modified" "file_modified" []; named "removed" "file_removed" []; named "renamed" "file_renamed" [ field "from" String ] ];
        };
        { name = "note_state"; cases = [ named "open" "note_open" []; named "resolved" "note_resolved" [] ] };
        {
          name = "pull_ruling";
          cases =
            [
              named "approve" "approve_pull" [];
              named "request_changes" "ask_changes" [ field "note" String ];
              named "comment" "comment_pull" [ field "note" String ];
            ];
        };
        { name = "pull_ending"; cases = [ named "merged" "ended_merged" []; named "closed" "ended_closed" [] ] };
        {
          name = "capability";
          cases =
            [
              named "calls" "may_call" [ field "integration" String ];
              named "places" "may_place" [ field "widget" String ];
              named "binds" "may_bind" [ field "chord" String ];
            ];
        };
        {
          name = "design_target";
          cases =
            [
              named "page" "shot_of_page" [ field "url" String ];
              named "file" "shot_of_file" [ field "path" String ];
              named "widget" "shot_of_widget" [ field "widget" String ];
            ];
        };
        {
          name = "design_check";
          cases =
            [
              named "contrast" "design_contrast" [];
              named "hierarchy" "design_hierarchy" [];
              named "spacing" "design_spacing" [];
              named "type_scale" "design_type_scale" [];
              named "overflow" "design_overflow" [];
              named "states" "design_states" [];
              named "density" "design_density" [];
              named "inset" "design_inset" [];
              named "alignment" "design_alignment" [];
              named "word_breaks" "design_word_breaks" [];
              named "clipped_text" "design_clipped_text" [];
              named "gaps" "design_gaps" [];
              named "field_icons" "design_field_icons" [];
              named "accessibility" "design_accessibility" [];
              named "hand_made" "design_hand_made" [];
              named "repeated" "design_repeated" [];
              named "behaviour" "design_behaviour" [];
              named "carbon" "design_carbon" [];
            ];
        };
        {
          name = "design_severity";
          cases =
            [ named "must_fix" "must_fix" []; named "should_fix" "should_fix" []; named "consider" "consider_fixing" []; named "verify" "verify_yourself" [] ];
        };
        {
          name = "browser_target";
          cases = [ named "element" "browser_element" [ field "node" Int ]; named "region" "browser_region" [ field "count" Int ] ];
        };
        {
          name = "browser_part";
          cases =
            [
              named "selector" "part_selector" [];
              named "html" "part_html" [];
              named "styles" "part_styles" [];
              named "crop" "part_crop" [];
              named "source" "part_source" [];
            ];
        };
        {
          name = "browser_driver";
          cases =
            [
              named "nobody" "nobody_drives" [];
              named "agent" "agent_drives" [ field "agent" String ];
              named "person" "person_drives" [ field "by" (Record "steerer") ];
            ];
        };
        {
          name = "browser_at";
          cases =
            [
              named "point" "at_point" [ field "x" Float; field "y" Float ];
              named "region" "at_region" [ field "box" (Record "browser_box") ];
              named "node" "at_node" [ field "node" Int ];
            ];
        };
        {
          name = "browser_aim";
          cases = [ named "pointing" "aim_pointing" []; named "picking" "aim_picking" []; named "banding" "aim_banding" [ field "box" (Record "browser_box") ] ];
        };
        {
          name = "browser_input";
          cases =
            [
              named "down" "input_down" [ field "x" Float; field "y" Float ];
              named "up" "input_up" [ field "x" Float; field "y" Float ];
              named "move" "input_move" [ field "x" Float; field "y" Float ];
              named "wheel" "input_wheel" [ field "x" Float; field "y" Float; field "dx" Float; field "dy" Float ];
              named "text" "input_text" [ field "text" String ];
              named "key" "input_key" [ field "key" String ];
              named "edit" "input_edit" [ field "edit" (Variant "browser_edit") ];
            ];
        };
        { name = "browser_edit"; cases = [ named "select_all" "edit_select_all" []; named "undo" "edit_undo" []; named "redo" "edit_redo" [] ] };
        { name = "browser_take"; cases = [ named "copy" "take_copy" []; named "cut" "take_cut" [] ] };
        { name = "browser_go"; cases = [ named "back" "go_back" []; named "forward" "go_forward" []; named "reload" "go_reload" [] ] };
        {
          name = "pin_resolver";
          cases = [ named "person" "resolved_by_person" [ field "by" (Record "steerer") ]; named "agent" "resolved_by_agent" [ field "agent" String ] ];
        };
      ];
    events =
      [
        { kind = "goal.created"; fields = [ field "goal" (Id "goal"); field "text" String ] };
        {
          kind = "agent.spawned";
          fields =
            [
              field "agent" (Id "agent");
              field "goal" (Id "goal");
              field "parent" (Option (Id "agent"));
              field "task" String;
              field "title" (Option String);
              field "role" (Option (Variant "agent_role"));
            ];
        };
        {
          kind = "agent.step";
          fields = [ field "agent" (Id "agent"); field "step" Int; field "description" String ];
        };
        { kind = "agent.message"; fields = [ field "agent" (Id "agent"); field "turn" Int; field "text" String ] };
        { kind = "agent.acted"; fields = [ field "agent" (Id "agent"); field "action" (Variant "chat_action") ] };
        { kind = "agent.finished"; fields = [ field "agent" (Id "agent"); field "summary" String ] };
        { kind = "agent.failed"; fields = [ field "agent" (Id "agent"); field "reason" String; field "report" (Option String) ] };
        {
          kind = "budget.tick";
          fields =
            [
              field "agent" (Id "agent");
              field "input_tokens" Int;
              field "output_tokens" Int;
              field "counted" (Option (Variant "token_count"));
              field "cached_tokens" (Option Int);
              field "written_tokens" (Option Int);
              field "model" (Option String);
              field "step" (Option (Variant "turn_step"));
              field "over" (Option Int);
            ];
        };
        {
          kind = "diff.staged";
          fields =
            [
              field "diff" (Id "diff");
              field "author" (Variant "author");
              field "claim" String;
              field "hunks" (List (Record "hunk"));
              field "unshown" (Option (List (Record "unshown_file")));
            ];
        };
        { kind = "workspace.suggested"; fields = [ field "goal" (Id "goal"); field "project" String; field "choices" (List (Record "workspace_choice")); field "direct" (Option String) ] };
        { kind = "diff.accepted"; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.returned"; fields = [ field "diff" (Id "diff"); field "note" String ] };
        { kind = "diff.rejected"; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.file_ruled"; fields = [ field "diff" (Id "diff"); field "file" String; field "ruling" (Variant "file_ruling") ] };
        { kind = "diff.applied"; fields = [ field "diff" (Id "diff"); field "checkout" String; field "files" (List (Record "applied_file")) ] };
        {
          kind = "decision.asked";
          fields =
            [
              field "decision" (Id "decision");
              field "agent" (Id "agent");
              field "question" String;
              field "options" (List String);
              field "elsewhere" (Option (Variant "elsewhere"));
              field "command" (Option String);
            ];
        };
        {
          kind = "decision.answered";
          fields = [ field "decision" (Id "decision"); field "choice" String; field "by" (Option (Record "steerer")) ];
        };
        {
          kind = "widget.installed";
          fields =
            [
              field "widget" (Id "widget");
              field "title" String;
              field "source" String;
              field "path" (Option String);
              field "config" (Option String);
            ];
        };
        {
          kind = "widget.failed";
          fields = [ field "widget" (Id "widget"); field "failure" (Variant "widget_failure") ];
        };
        { kind = "widget.kept"; fields = [ field "widget" (Id "widget"); field "failure" (Variant "widget_failure") ] };
        { kind = "widget.waiting"; fields = [ field "widget" (Id "widget"); field "integration" String ] };
        { kind = "widget.dropped"; fields = [ field "widget" (Id "widget"); field "config" (Option String) ] };
        { kind = "mount.online"; fields = [ field "mount" String; field "widget" (Option (Id "widget")) ] };
        {
          kind = "app.installed";
          fields =
            [
              field "app" String;
              field "version" String;
              field "hash" String;
              field "seal" (Variant "app_seal");
              field "source" String;
              field "rights" (List String);
            ];
        };
        {
          kind = "app.updated";
          fields =
            [
              field "app" String;
              field "from" String;
              field "version" String;
              field "hash" String;
              field "seal" (Variant "app_seal");
              field "source" String;
              field "grown" (List String);
            ];
        };
        { kind = "app.removed"; fields = [ field "app" String; field "version" String; field "data" (Variant "app_data") ] };
        { kind = "mount.offline"; fields = [ field "mount" String; field "widget" (Option (Id "widget")); field "why" String ] };
        {
          kind = "machine.connected";
          fields = [ field "machine" String; field "target" String; field "path" String; field "mount" String; field "access" (Variant "machine_access") ];
        };
        { kind = "machine.disconnected"; fields = [ field "machine" String ] };
        {
          kind = "widget.live";
          fields = [ field "widget" (Id "widget"); field "shape" (Variant "widget_shape"); field "parts" (List (Variant "widget_part")) ];
        };
        {
          kind = "person.invited";
          fields =
            [ field "person" (Id "person"); field "name" String; field "colour" String; field "role" (Variant "role") ];
        };
        { kind = "device.paired"; fields = [ field "device" (Id "device"); field "name" String; field "pairing" String ] };
        { kind = "device.asked"; fields = [ field "pairing" String; field "name" String; field "expires" Float ] };
        { kind = "device.declined"; fields = [ field "pairing" String ] };
        { kind = "device.revoked"; fields = [ field "device" (Id "device"); field "by" (Variant "revoker") ] };
        { kind = "push.subscribed"; fields = [ field "device" (Id "device") ] };
        { kind = "push.unsubscribed"; fields = [ field "device" (Id "device"); field "ending" (Variant "push_ending") ] };
        {
          kind = "comment.added";
          fields =
            [
              field "comment" (Id "comment");
              field "thread" (Option (Id "comment"));
              field "target" (Variant "target");
              field "author" (Id "person");
              field "text" String;
            ];
        };
        { kind = "thread.resolved"; fields = [ field "thread" (Id "comment"); field "by" (Id "person") ] };
        {
          kind = "goal.launched";
          fields = [ field "goal" (Id "goal"); field "budget" Int; field "branch" String; field "model" String ];
        };
        { kind = "goal.ended"; fields = [ field "goal" (Id "goal"); field "ending" (Variant "goal_ending") ] };
        {
          kind = "goal.measured";
          fields =
            [
              field "goal" (Id "goal");
              field "turns" Int;
              field "input_tokens" Int;
              field "cached_tokens" Int;
              field "output_tokens" Int;
              field "seconds" Float;
              field "waited_seconds" (Option Float);
            ];
        };
        {
          kind = "agent.touched";
          fields = [ field "agent" (Id "agent"); field "read" (List String); field "changed" (List String) ];
        };
        { kind = "agent.ran"; fields = [ field "agent" (Id "agent"); field "command" String; field "code" Int ] };
        { kind = "agent.noted"; fields = [ field "agent" (Id "agent"); field "notes" (List (Variant "agent_note")) ] };
        { kind = "agent.stopped"; fields = [ field "agent" (Id "agent"); field "cause" (Variant "stop_cause") ] };
        {
          kind = "goal.budget_raised";
          fields = [ field "goal" (Id "goal"); field "previous" Int; field "budget" Int; field "by" String ];
        };
        { kind = "agent.resumed"; fields = [ field "agent" (Id "agent"); field "replayed" Int ] };
        { kind = "agent.thought"; fields = [ field "agent" (Id "agent"); field "thinking" String; field "seconds" Float ] };
        {
          kind = "goal.routed";
          fields = [ field "goal" (Id "goal"); field "target" (Variant "goal_target"); field "by" (Variant "routing") ];
        };
        { kind = "agent.faulted"; fields = [ field "agent" (Id "agent"); field "fault" (Variant "agent_fault") ] };
        {
          kind = "consent.asked";
          fields =
            [
              field "consent" (Id "consent");
              field "asker" (Variant "asker");
              field "call" (Variant "consent_call");
              field "steered" (Option (Record "steering"));
              field "reach" (Option (Variant "call_reach"));
              field "said" (Option String);
              field "control" (Option Json);
              field "binds" (Option (Variant "shell_grant"));
              field "question" (Option (Id "question"));
            ];
        };
        { kind = "consent.answered"; fields = [ field "consent" (Id "consent"); field "grant" (Variant "grant"); field "by" (Option (Record "steerer")) ] };
        { kind = "integration.called"; fields = [ field "asker" (Variant "asker"); field "call" (Variant "consent_call"); field "by" (Option (Record "steerer")) ] };
        { kind = "diff.merged"; fields = [ field "diff" (Id "diff"); field "goal" (Id "goal"); field "commit" String ] };
        {
          kind = "merge.conflicted";
          fields = [ field "diff" (Id "diff"); field "goal" (Id "goal"); field "files" (List String) ];
        };
        { kind = "merge.resolved"; fields = [ field "diff" (Id "diff"); field "side" (Variant "side") ] };
        {
          kind = "schedule.created";
          fields = [ field "schedule" (Id "schedule"); field "text" String; field "every_minutes" Int; field "runs" (Option Int) ];
        };
        { kind = "schedule.paused"; fields = [ field "schedule" (Id "schedule") ] };
        { kind = "schedule.resumed"; fields = [ field "schedule" (Id "schedule") ] };
        { kind = "schedule.deleted"; fields = [ field "schedule" (Id "schedule") ] };
        { kind = "schedule.fired"; fields = [ field "schedule" (Id "schedule"); field "firing" (Variant "firing") ] };
        { kind = "goal.contexted"; fields = [ field "goal" (Id "goal"); field "items" (List (Record "context_item")) ] };
        { kind = "agent.ruled"; fields = [ field "agent" (Id "agent"); field "rules" (List (Record "rule_applied")) ] };
        {
          kind = "question.asked";
          fields =
            [
              field "question" (Id "question");
              field "text" String;
              field "items" (List (Record "context_item"));
              field "conversation" (Option (Id "conversation"));
              field "turn" (Option String);
            ];
        };
        {
          kind = "question.step";
          fields = [ field "question" (Id "question"); field "step" Int; field "description" String ];
        };
        { kind = "question.touched"; fields = [ field "question" (Id "question"); field "read" (List String) ] };
        { kind = "question.message"; fields = [ field "question" (Id "question"); field "text" String; field "item" (Option String) ] };
        { kind = "question.acted"; fields = [ field "question" (Id "question"); field "action" (Variant "chat_action") ] };
        { kind = "question.helped"; fields = [ field "question" (Id "question"); field "helpers" (List (Record "helper_begun")) ] };
        { kind = "question.planned"; fields = [ field "question" (Id "question"); field "steps" (List (Record "plan_step")) ] };
        { kind = "question.widget"; fields = [ field "question" (Id "question"); field "widget" (Id "widget"); field "source" String; field "previous" (Option String) ] };
        { kind = "question.widget_preview"; fields = [ field "preview" (Record "chat_widget_preview") ] };
        { kind = "question.widget_undone"; fields = [ field "question" (Id "question"); field "widget" (Id "widget") ] };
        {
          kind = "question.answered";
          fields =
            [
              field "question" (Id "question");
              field "answer" String;
              field "sources" (List (Record "citation"));
              field "tokens" Int;
              field "cost_usd" (Option Float);
            ];
        };
        { kind = "groom.changed"; fields = [ field "groom" (Record "groom") ] };
        { kind = "question.failed"; fields = [ field "question" (Id "question"); field "fault" (Variant "question_fault") ] };
        { kind = "viewer.set"; fields = [ field "viewer" String; field "setting" (Variant "viewer_setting") ] };
        { kind = "layout.committed"; fields = [ field "viewer" String; field "layout" String; field "change" (Variant "layout_change") ] };
        {
          kind = "arrangement.committed";
          fields =
            [
              field "person" (Id "person");
              field "device" String;
              field "form" (Variant "device_form");
              field "layout" String;
              field "changes" (List (Variant "layout_change"));
            ];
        };
        { kind = "pack.installed"; fields = [ field "widget" (Id "widget"); field "pack" String ] };
        { kind = "workspace.built"; fields = [ field "stack" (List (Record "layer_entry")); field "mode" (Variant "stack_mode") ] };
        { kind = "workspace.failed"; fields = [ field "scope" (Variant "layer_scope"); field "path" String; field "failure" (Variant "layer_failure") ] };
        { kind = "workspace.fell_back"; fields = [ field "fallback" (Variant "fallback"); field "stack" (List (Record "layer_entry")) ] };
        {
          kind = "layer.proposed";
          fields =
            [
              field "proposal" (Id "proposal");
              field "scope" (Variant "layer_scope");
              field "path" String;
              field "source" String;
              field "changes" (List (Variant "layer_change"));
              field "before" (List (Record "status_fact"));
              field "after" (List (Record "status_fact"));
              field "capabilities" (List (Variant "capability"));
            ];
        };
        { kind = "layer.accepted"; fields = [ field "proposal" (Id "proposal"); field "path" String ] };
        { kind = "layer.declined"; fields = [ field "proposal" (Id "proposal") ] };
        { kind = "pull.landed"; fields = [ field "snapshot" (Record "pull_snapshot") ] };
        {
          kind = "pull.ruled";
          fields =
            [
              field "pull" (Id "pull");
              field "revision" String;
              field "ruling" (Variant "pull_ruling");
              field "by" (Id "person");
              field "name" String;
              field "review" String;
            ];
        };
        { kind = "pull.ended"; fields = [ field "pull" (Id "pull"); field "ending" (Variant "pull_ending") ] };
        { kind = "member.joined"; fields = [ field "person" String; field "name" String; field "role" String; field "team" String ] };
        {
          kind = "access.requested";
          fields = [ field "access" (Id "access"); field "capability" String; field "reason" String; field "approvers" (List String) ];
        };
        {
          kind = "access.asked";
          fields = [ field "access" (Id "access"); field "person" String; field "name" String; field "capability" String; field "reason" String ];
        };
        { kind = "access.granted"; fields = [ field "access" (Id "access"); field "by" String ] };
        { kind = "access.denied"; fields = [ field "access" (Id "access"); field "by" String; field "note" String ] };
        { kind = "work.imported"; fields = [ field "source" String; field "path" String; field "objects" Int; field "links" Int ] };
        {
          kind = "review.ruled";
          fields =
            [ field "item" (Variant "review_item"); field "by" String; field "name" String; field "role" (Variant "team_role"); field "verdict" (Variant "verdict"); field "stamp" String ];
        };
        { kind = "review.stood"; fields = [ field "item" (Variant "review_item"); field "standing" (Variant "review_standing") ] };
        { kind = "goal.asked"; fields = [ field "goal" (Id "goal"); field "by" String; field "name" String ] };
        {
          kind = "invite.issued";
          fields =
            [
              field "invite" String;
              field "person" String;
              field "name" String;
              field "role" (Variant "team_role");
              field "expires" Int;
              field "by" String;
              field "scope" (Option (Variant "invite_scope"));
            ];
        };
        { kind = "invite.revoked"; fields = [ field "invite" String; field "by" String ] };
        { kind = "member.signed_in"; fields = [ field "person" String; field "name" String; field "role" (Variant "team_role"); field "entry" (Variant "entry") ] };
        { kind = "member.departed"; fields = [ field "person" String; field "by" String ] };
        { kind = "github.connected"; fields = [ field "person" String; field "login" String ] };
        {
          kind = "design.shot";
          fields =
            [
              field "shot" (Id "shot");
              field "agent" (Option (Id "agent"));
              field "target" (Variant "design_target");
              field "width" Int;
              field "height" Int;
              field "label" String;
            ];
        };
        {
          kind = "goal.followed";
          fields =
            [
              field "goal" (Id "goal");
              field "turn" Int;
              field "text" String;
              field "target" (Variant "follow_target");
              field "by" (Option (Record "steerer"));
              field "comment" (Option (Id "comment"));
            ];
        };
        { kind = "wheel.taken"; fields = [ field "goal" (Id "goal"); field "by" (Record "steerer") ] };
        { kind = "wheel.handed"; fields = [ field "goal" (Id "goal"); field "by" (Record "steerer"); field "holder" (Record "steerer") ] };
        {
          kind = "wheel.interjected";
          fields =
            [
              field "goal" (Id "goal");
              field "interjection" (Id "interjection");
              field "agent" (Option (Id "agent"));
              field "by" (Record "steerer");
              field "text" String;
              field "source" (Variant "interjection_source");
            ];
        };
        { kind = "wheel.let_in"; fields = [ field "interjection" (Id "interjection"); field "by" (Variant "let_in_by") ] };
        { kind = "wheel.reached"; fields = [ field "interjection" (Id "interjection"); field "agent" (Id "agent") ] };
        {
          kind = "chat.queued";
          fields =
            [
              field "chat" (Variant "session_ref");
              field "by" (Record "steerer");
              field "text" String;
              field "attachments" (Option (List (Record "chat_attachment")));
              field "before" (Option Int);
            ];
        };
        { kind = "chat.queue_started"; fields = [ field "number" Int ] };
        { kind = "chat.queue_finished"; fields = [ field "number" Int; field "failure" (Option String); field "withdrawn" (Option (Record "steerer")) ] };
        { kind = "chat.placed"; fields = [ field "session" (Variant "session_ref"); field "place" (Record "chat_location") ] };
        { kind = "chat.edits_chosen"; fields = [ field "session" (Variant "session_ref"); field "choice" (Variant "edits_choice") ] };
        { kind = "pull_review.opened"; fields = [ field "session" (Variant "session_ref"); field "pull" (Record "pulled") ] };
        { kind = "pull_review.remarked"; fields = [ field "session" (Variant "session_ref"); field "remark" (Record "pull_remark") ] };
        { kind = "pull_review.dropped"; fields = [ field "session" (Variant "session_ref"); field "remark" (Id "remark") ] };
        { kind = "pull_review.worded"; fields = [ field "session" (Variant "session_ref"); field "answer" (Variant "review_answer"); field "words" String ] };
        {
          kind = "pull_review.sent";
          fields =
            [ field "session" (Variant "session_ref"); field "answer" (Variant "review_answer"); field "words" String; field "remarks" (List (Id "remark")); field "url" String ];
        };
        { kind = "chat.moved"; fields = [ field "session" (Variant "session_ref"); field "into" String; field "by" (Variant "chat_mover") ] };
        { kind = "chat.appeared"; fields = [ field "widget" (Id "widget"); field "place" (Variant "chat_place") ] };
        { kind = "chat.vanished"; fields = [ field "widget" (Id "widget") ] };
        { kind = "clip.changed"; fields = [ field "widget" (Id "widget"); field "clip" (Id "clip"); field "change" (Variant "clip_change") ] };
        {
          kind = "chat.access_granted";
          fields =
            [ field "app" String; field "widget" (Id "widget"); field "title" String; field "rights" (List String); field "opens" (List (Variant "subject_kind")) ];
        };
        { kind = "chat.access_removed"; fields = [ field "app" String ] };
        { kind = "bar.placed"; fields = [ field "app" String; field "standing" (Variant "bar_standing") ] };
        { kind = "chat.opener_set"; fields = [ field "subject" (Variant "subject_kind"); field "widget" (Option (Id "widget")) ] };
        { kind = "chat.handed"; fields = [ field "widget" (Id "widget"); field "subject" (Variant "chat_subject") ] };
        { kind = "worktree.retired"; fields = [ field "path" String; field "work" (Variant "worktree_work") ] };
        { kind = "run.asked"; fields = [ field "ask" (Id "decision"); field "agent" (Id "agent"); field "commands" (List String); field "folder" String ] };
        { kind = "run.answered"; fields = [ field "ask" (Id "decision"); field "answer" (Variant "run_reply") ] };
        {
          kind = "capability.asked";
          fields = [ field "ask" (Id "decision"); field "asker" (Variant "capability_asker"); field "capability" (Variant "turn_capability"); field "why" String; field "command" (Option String) ];
        };
        { kind = "capability.answered"; fields = [ field "ask" (Id "decision"); field "answer" (Variant "capability_reply") ] };
        { kind = "goal.rewound"; fields = [ field "goal" (Id "goal"); field "turn" Int ] };
        { kind = "session.set"; fields = [ field "goal" (Id "goal"); field "setting" (Variant "session_setting"); field "by" String ] };
        { kind = "session.undone"; fields = [ field "goal" (Id "goal"); field "by" String ] };
        { kind = "session.marked"; fields = [ field "session" (Variant "session_ref"); field "pin" (Variant "session_pin") ] };
        { kind = "log.repaired"; fields = [ field "backup" String; field "lines" (List Int) ] };
        {
          kind = "log.set_aside";
          fields = [ field "kind" (Option String); field "reason" (Variant "set_aside"); field "bytes" Int; field "file" String ];
        };
        {
          kind = "widget.aimed";
          fields = [ field "goal" (Id "goal"); field "aim" (Variant "widget_aim"); field "by" (Variant "aimed_by"); field "reason" String ];
        };
        {
          kind = "widget.made";
          fields =
            [
              field "goal" (Id "goal");
              field "widget" (Id "widget");
              field "path" String;
              field "previous" (Option String);
              field "source" (Option String);
              field "config" (Option String);
            ];
        };
        {
          kind = "goal.arranged";
          fields =
            [
              field "goal" (Id "goal");
              field "ops" (List (Variant "arrangement_op"));
              field "said" String;
              field "before" (List (Record "layout_sheet"));
              field "audience" (Option (Variant "audience"));
            ];
        };
        { kind = "goal.unarranged"; fields = [ field "goal" (Id "goal") ] };
        {
          kind = "question.arranged";
          fields =
            [ field "question" (Id "question"); field "ops" (List (Variant "arrangement_op")); field "said" String; field "audience" (Option (Variant "audience")) ];
        };
        { kind = "agent.unresponsive"; fields = [ field "agent" (Id "agent"); field "minutes" Int; field "waiting" (Variant "agent_wait") ] };
        { kind = "agent.responding"; fields = [ field "agent" (Id "agent") ] };
        { kind = "agent.retried"; fields = [ field "agent" (Id "agent"); field "replayed" Int ] };
        { kind = "room.opened"; fields = [ field "conversation" (Id "conversation"); field "branch" String; field "head" String; field "owner" (Record "steerer") ] };
        { kind = "room.joined"; fields = [ field "conversation" (Id "conversation"); field "agent" (Record "room_agent") ] };
        { kind = "room.roles"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "roles" (List (Variant "room_role")) ] };
        { kind = "room.agents_set"; fields = [ field "conversation" (Id "conversation"); field "agents" (Variant "room_agents"); field "by" (Record "steerer") ] };
        { kind = "room.agent_paused"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "state" (Variant "brought_state"); field "by" (Record "steerer") ] };
        {
          kind = "room.owner_asked";
          fields =
            [
              field "conversation" (Id "conversation");
              field "agent" String;
              field "name" String;
              field "ask" Int;
              field "owner" (Record "steerer");
              field "about" (Variant "owner_about");
            ];
        };
        {
          kind = "room.owner_answered";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "ask" Int; field "answer" (Variant "owner_answer"); field "by" (Record "steerer") ];
        };
        { kind = "room.agent_left"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "by" (Record "steerer") ] };
        {
          kind = "room.spent";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "payer" (Record "steerer"); field "tokens" Int; field "cost" (Option Float) ];
        };
        {
          kind = "room.narrowed";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "allowed" (Option (List (Variant "room_role"))) ];
        };
        { kind = "room.task_written"; fields = [ field "conversation" (Id "conversation"); field "title" String; field "by" (Variant "room_party") ] };
        { kind = "room.task_titled"; fields = [ field "conversation" (Id "conversation"); field "task" Int; field "title" String ] };
        {
          kind = "room.claimed";
          fields =
            [
              field "conversation" (Id "conversation");
              field "task" Int;
              field "agent" String;
              field "holds" (List String);
              field "by" (Variant "room_party");
              field "seen" (Option Int);
            ];
        };
        {
          kind = "room.said";
          fields = [ field "conversation" (Id "conversation"); field "from" String; field "addressed" String; field "text" String; field "hops" Int ];
        };
        {
          kind = "room.turn_began";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "answering" (Variant "room_party"); field "hops" Int ];
        };
        { kind = "room.stepped"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "step" String ] };
        { kind = "room.acted"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "action" (Variant "chat_action") ] };
        {
          kind = "room.edited";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "path" String; field "added" Int; field "removed" Int ];
        };
        {
          kind = "room.spoke";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "answering" (Option (Variant "room_party")); field "text" String ];
        };
        { kind = "room.turn_ended"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "failure" (Option String) ] };
        { kind = "room.caught_up"; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "head" String ] };
        {
          kind = "room.checkpoint";
          fields =
            [
              field "conversation" (Id "conversation");
              field "agent" String;
              field "number" Int;
              field "commit" String;
              field "files" Int;
              field "turn" Int;
              field "outcome" (Variant "checkpoint_outcome");
              field "git" (List String);
            ];
        };
        {
          kind = "design.critiqued";
          fields = [ field "shot" (Id "shot"); field "scale" String; field "findings" (List (Record "design_finding")) ];
        };
        { kind = "browser.pinned"; fields = [ field "pin" (Record "page_pin") ] };
        { kind = "browser.pin_resolved"; fields = [ field "pin" Int; field "by" (Variant "pin_resolver") ] };
        { kind = "browser.driven"; fields = [ field "driver" (Variant "browser_driver"); field "said" String ] };
      ];
    commands =
      [
        { kind = "input.submit"; about = "Submit text to the project's input line, as typing it and pressing Enter."; fields = [ field "text" String ] };
        { kind = "log.since"; about = "Follow the project log from this sequence number on."; fields = [ field "seq" Int ] };
        { kind = "diff.accept"; about = "Accept a staged diff: its hunks are written to the files."; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.return"; about = "Return a staged diff to its author with a note."; fields = [ field "diff" (Id "diff"); field "note" String ] };
        { kind = "diff.reject"; about = "Reject a staged diff."; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.file_rule"; about = "Rule on one file of a staged diff: keep or discard it."; fields = [ field "diff" (Id "diff"); field "file" String; field "ruling" (Variant "file_ruling") ] };
        {
          kind = "decision.answer"; about = "Answer a decision an agent asked for, by its choice.";
          fields = [ field "decision" (Id "decision"); field "choice" String ];
        };
        { kind = "file.list"; about = "List the project's files that match a query."; fields = [ field "query" String ] };
        { kind = "file.open"; about = "Open a project file to read it."; fields = [ field "path" String ] };
        {
          kind = "file.save"; about = "Save a project file over the version it was opened at.";
          fields = [ field "path" String; field "base" String; field "text" String ];
        };
        { kind = "file.external"; about = "Open a project file in the computer's own editor."; fields = [ field "path" String ] };
        {
          kind = "widget.event"; about = "Press a control of a widget, at a path of its tree as drawn at a display version, with a field's text.";
          fields = [ field "widget" (Id "widget"); field "version" (Option Int); field "path" Json; field "text" (Option String) ];
        };
        { kind = "widget.pointer"; about = "Move or press a pointer on a widget's canvas, at a path of its tree as drawn at a display version."; fields = [ field "widget" (Id "widget"); field "version" (Option Int); field "path" Json; field "pointer" (Record "pointer") ] };
        {
          kind = "tool.call"; about = "Call a tool of a connected integration by name, with its arguments.";
          fields =
            [ field "call" String; field "integration" String; field "tool" String; field "arguments" Json ];
        };
        {
          kind = "widget.create"; about = "Make a new widget from one tool of an integration.";
          fields =
            [
              field "name" (Option String);
              field "integration" String;
              field "tool" String;
              field "arguments" Json;
            ];
        };
        { kind = "widget.create_from_bus"; about = "Make a new widget that draws one of TeaIDE's feeds."; fields = [ field "name" (Option String); field "source" String ] };
        { kind = "widget.undo"; about = "Undo the widget change of a native chat turn."; fields = [ field "question" (Id "question"); field "widget" (Id "widget") ] };
        {
          kind = "comment.on_file"; about = "Comment on a quoted line range of a file in a room.";
          fields =
            [
              field "room" String;
              field "anchor" String;
              field "head" String;
              field "quote" String;
              field "text" String;
            ];
        };
        { kind = "comment.on_widget"; about = "Comment on a widget."; fields = [ field "widget" (Id "widget"); field "text" String ] };
        { kind = "comment.on_node"; about = "Comment on a node of the project map."; fields = [ field "node" String; field "text" String ] };
        { kind = "comment.reply"; about = "Reply in a comment thread."; fields = [ field "thread" (Id "comment"); field "text" String ] };
        { kind = "thread.resolve"; about = "Resolve a comment thread."; fields = [ field "thread" (Id "comment") ] };
        {
          kind = "person.invite"; about = "Invite a person by name, with a role, a lifetime in hours, a scope (the project or one chat) and an audience (anyone with the link, or only the owner's company; the company when there is one); answers the invite link.";
          fields = [ field "name" String; field "role" (Option (Variant "team_role")); field "hours" (Option Int); field "scope" (Option (Variant "invite_scope")); field "audience" (Option (Variant "invite_audience")) ];
        };
        { kind = "invite.revoke"; about = "Revoke a live invite link by its id."; fields = [ field "invite" String ] };
        { kind = "room.agents_rule"; about = "Set which agents a chat's room admits and the rules for brought ones."; fields = [ field "conversation" (Id "conversation"); field "agents" (Variant "room_agents") ] };
        { kind = "room.agent_pause"; about = "Pause or resume a brought agent in a chat's room."; fields = [ field "conversation" (Id "conversation"); field "agent" String; field "state" (Variant "brought_state") ] };
        { kind = "room.agent_remove"; about = "Take a brought agent out of a chat's room."; fields = [ field "conversation" (Id "conversation"); field "agent" String ] };
        { kind = "room.bring"; about = "Bring your own agent into a chat's room, on your terms."; fields = [ field "conversation" (Id "conversation"); field "runtime" (Variant "brought_runtime"); field "terms" (Record "brought_terms") ] };
        { kind = "room.offers"; about = "List the agents you could bring into a chat's room, and its rules."; fields = [ field "conversation" (Id "conversation") ] };
        {
          kind = "room.owner_answer"; about = "Answer, as its owner, what your brought agent asks you in a room.";
          fields = [ field "conversation" (Id "conversation"); field "agent" String; field "ask" Int; field "answer" (Variant "owner_answer") ];
        };
        { kind = "github.connect"; about = "Connect your GitHub account with a token."; fields = [ field "token" String ] };
        { kind = "integration.secret"; about = "Keep a secret an integration needs, in the keychain."; fields = [ field "integration" String; field "variable" String; field "value" String ] };
        { kind = "integration.use"; about = "Use an integration live, as a demo, or turn it off."; fields = [ field "integration" String; field "use" (Variant "integration_side") ] };
        { kind = "widget.drop"; about = "Remove a widget from the workspace."; fields = [ field "widget" (Id "widget") ] };
        { kind = "widget.restore"; about = "Bring a removed widget back."; fields = [ field "widget" (Id "widget") ] };
        { kind = "device.pair"; about = "Make a pairing code and link for a phone or tablet."; fields = [ field "replaces" (Option String) ] };
        { kind = "device.revoke"; about = "Unpair a paired device."; fields = [ field "device" (Id "device") ] };
        { kind = "device.asks"; about = "List the phones that asked through the cloud to pair, with the code this computer shows for each."; fields = [] };
        { kind = "device.decline"; about = "Turn down a phone that asked to pair through the cloud: its code stops working."; fields = [ field "pairing" String ] };
        { kind = "wifi.set"; about = "Turn on or off whether phones on this Wi-Fi reach this computer."; fields = [ field "switch" (Variant "wifi_switch") ] };
        { kind = "push.subscribe"; about = "Subscribe this device to push notifications."; fields = [ field "subscription" Json ] };
        { kind = "push.unsubscribe"; about = "Unsubscribe a device's push endpoint."; fields = [ field "endpoint" String ] };
        { kind = "push.test"; about = "Send a test push notification to a paired device."; fields = [ field "device" (Id "device") ] };
        {
          kind = "cloud.sign_in";
          about = "Sign this computer in to the person's TeaIDE account: with a provider or their company's sign-in, finished in the browser, or by name on a server that allows that.";
          fields = [ field "way" (Variant "cloud_way") ];
        };
        { kind = "cloud.sign_in_stop"; about = "Stop the sign-in that waits for the browser."; fields = [] };
        { kind = "cloud.sign_in_reopen"; about = "Open the browser's sign-in page again."; fields = [] };
        { kind = "cloud.sign_out"; about = "Sign this computer out of the TeaIDE account."; fields = [] };
        { kind = "cloud.revoke"; about = "Remove a device from the TeaIDE account."; fields = [ field "device" String ] };
        {
          kind = "cloud.company";
          about = "Set up the person's company in the TeaIDE cloud, look for its domain's record now, set whom colleagues may share with, or name an admin.";
          fields = [ field "act" (Variant "company_act") ];
        };
        { kind = "source.watch"; about = "Watch these data sources; their values come back as they change."; fields = [ field "sources" (List String) ] };
        { kind = "auto.view"; about = "Draw any value as Auto.view would."; fields = [ field "call" String; field "value" Json ] };
        { kind = "goal.stop"; about = "Stop a running goal."; fields = [ field "goal" (Id "goal") ] };
        { kind = "question.stop"; about = "Stop an agent answering a question, optionally keeping its current widget preview."; fields = [ field "question" (Id "question"); field "keep" (Option (Record "widget_revision")) ] };
        { kind = "question.look"; about = "See the command an agent answering a question runs now: whether it works, and the end of its output."; fields = [ field "question" (Id "question") ] };
        { kind = "question.skip"; about = "End the command an agent runs now, by the key question.look gives; the agent goes on without it."; fields = [ field "question" (Id "question"); field "command" String ] };
        { kind = "chat.action"; about = "Run an action the model provider offers, such as signing in."; fields = [ field "action" (Variant "provider_action") ] };
        { kind = "goal.continue"; about = "Continue a goal that ran out of budget, with more budget."; fields = [ field "goal" (Id "goal"); field "budget" Int ] };
        { kind = "agent.stop"; about = "Stop an agent."; fields = [ field "agent" (Id "agent") ] };
        { kind = "agent.retry"; about = "Run a failed agent again."; fields = [ field "agent" (Id "agent") ] };
        { kind = "consent.answer"; about = "Answer a consent card: once, always, or deny."; fields = [ field "consent" (Id "consent"); field "grant" String ] };
        { kind = "consent.revoke"; about = "Take back an Always given on a consent card."; fields = [ field "consent" (Id "consent") ] };
        { kind = "merge.resolve"; about = "Resolve a merge conflict of a diff by picking a side."; fields = [ field "diff" (Id "diff"); field "side" String ] };
        { kind = "editor.focused"; about = "Tell the core which file the editor shows now."; fields = [ field "path" (Option String) ] };
        { kind = "ref.focused"; about = "Tell the core which reference the person is looking at."; fields = [ field "ref" (Option String) ] };
        { kind = "conversation.ask"; about = "Ask the project's agent a question in a new conversation."; fields = [ field "question" String; field "context" Json ] };
        {
          kind = "conversation.reply"; about = "Reply in a conversation.";
          fields = [ field "conversation" (Id "conversation"); field "text" String; field "context" Json ];
        };
        { kind = "conversation.fork"; about = "Fork a conversation at one of its turns."; fields = [ field "conversation" (Id "conversation"); field "turn" String ] };
        {
          kind = "chat.say"; about = "Say something in a chat: its session (or the current one), how to deliver it, attachments, and the agent addressed.";
          fields =
            [
              field "text" String;
              field "session" (Option (Variant "session_ref"));
              field "delivery" (Option (Variant "chat_delivery"));
              field "attachments" (Option (List (Record "chat_upload")));
              field "addressed" (Option String);
              field "groom_with" (Option (Variant "configured_model"));
            ];
        };
        {
          kind = "groom.step"; about = "Go on with a task two models think through: begin or decline it, answer its questions, change the answers, start the task, or stop.";
          fields = [ field "conversation" (Id "conversation"); field "groom" (Id "groom"); field "step" (Variant "groom_step") ];
        };
        { kind = "chat.start"; about = "Start a chat from a conversation with a first message."; fields = [ field "conversation" (Id "conversation"); field "text" String ] };
        {
          kind = "chat.new"; about = "Start a new chat with a first message, in a place.";
          fields =
            [ field "text" String; field "place" (Variant "new_chat_place"); field "attachments" (Option (List (Record "chat_upload"))); field "waiting" (Option String); field "groom_with" (Option (Variant "configured_model")) ];
        };
        { kind = "chat.place"; about = "Move a chat to another place: a project, a checkout or a worktree."; fields = [ field "session" (Variant "session_ref"); field "change" (Variant "place_change") ] };
        { kind = "chat.edits_choose"; about = "Choose what becomes of a chat's edits."; fields = [ field "session" (Variant "session_ref"); field "choice" (Variant "edits_choice") ] };
        {
          kind = "review.remark"; about = "Write a comment on a line of the pull request a chat reviews, or change one that is not sent.";
          fields =
            [ field "session" (Variant "session_ref"); field "remark" (Option (Id "remark")); field "path" String; field "line" (Variant "pull_line"); field "text" String ];
        };
        { kind = "review.drop"; about = "Take a comment that is not sent out of a chat's review."; fields = [ field "session" (Variant "session_ref"); field "remark" (Id "remark") ] };
        {
          kind = "review.send"; about = "Send a chat's review of a pull request to GitHub under the person's name.";
          fields = [ field "session" (Variant "session_ref"); field "answer" (Variant "review_answer"); field "words" String ];
        };
        { kind = "chat.relay"; about = "Send a chat's command to the core of another project."; fields = [ field "project" String; field "command" Json ] };
        { kind = "chat.present"; about = "Tell the core which chat the person is in now."; fields = [ field "session" (Option (Variant "session_ref")) ] };
        { kind = "person.active"; about = "Tell the core the person is at this window now, in whichever app."; fields = [] };
        { kind = "bar.place"; about = "Put an app's widget in the app bar or take it out of it."; fields = [ field "app" String; field "standing" (Variant "bar_standing") ] };
        { kind = "chat.access_remove"; about = "Take an app's access to chats away."; fields = [ field "app" String ] };
        { kind = "chat.opener"; about = "Pick the widget that opens a kind of chat subject."; fields = [ field "subject" (Variant "subject_kind"); field "widget" (Option (Id "widget")) ] };
        { kind = "chat.open"; about = "Open a chat subject with a widget."; fields = [ field "widget" (Id "widget"); field "subject" (Variant "chat_subject") ] };
        { kind = "dictation.prepare"; about = "Ask what dictation this computer offers."; fields = [] };
        { kind = "dictation.configure"; about = "Configure the speech-to-text service for dictation."; fields = [ field "base_url" String; field "model" String; field "key" (Option String) ] };
        { kind = "dictation.audio"; about = "Send a step of a dictation take, or of a widget's recording whose clip is the take."; fields = [ field "take" String; field "step" (Variant "dictation_step") ] };
        { kind = "worktree.retire"; about = "Retire a worktree, keeping or dropping its work."; fields = [ field "path" String; field "work" (Variant "worktree_work") ] };
        { kind = "model.settings"; about = "Read the model settings of the project or a chat."; fields = [ field "session" (Option (Variant "session_ref")) ] };
        { kind = "model.configure"; about = "Configure a model for the project."; fields = [ field "choice" (Variant "configured_model"); field "key" (Option String) ] };
        { kind = "chat.model"; about = "Pick the model one chat uses."; fields = [ field "session" (Variant "session_ref"); field "choice" (Option (Variant "configured_model")) ] };
        { kind = "display.attach"; about = "Attach a compositor to the surfaces it holds."; fields = [ field "surfaces" (List (Record "held")) ] };
        { kind = "display.acks"; about = "Acknowledge painted frames of surfaces."; fields = [ field "acks" (List (Record "painted")) ] };
        { kind = "surface.visibility"; about = "Tell the core whether a surface is visible."; fields = [ field "surface" (Id "widget"); field "visibility" (Variant "visibility") ] };
        {
          kind = "conversation.set"; about = "Change a setting of a conversation.";
          fields = [ field "conversation" (Id "conversation"); field "setting" (Variant "conversation_setting") ];
        };
        { kind = "layout.attach"; about = "Attach to the arrangement of a device."; fields = [ field "device" String; field "form" (Variant "device_form") ] };
        {
          kind = "layout.commit"; about = "Commit changes to a device's arrangement.";
          fields = [ field "device" String; field "form" (Variant "device_form"); field "layout" String; field "changes" (List (Variant "layout_change")) ];
        };
        { kind = "layout.save"; about = "Save a layout as a layer of the workspace program."; fields = [ field "pack" String; field "name" String; field "frame" Json ] };
        { kind = "layer.accept"; about = "Accept a proposed workspace layer."; fields = [ field "proposal" (Id "proposal") ] };
        { kind = "layer.decline"; about = "Decline a proposed workspace layer."; fields = [ field "proposal" (Id "proposal") ] };
        { kind = "pull.rule"; about = "Rule on a pull request in the review queue."; fields = [ field "pull" (Id "pull"); field "ruling" (Variant "pull_ruling") ] };
        { kind = "access.answer"; about = "Answer an access request."; fields = [ field "access" (Id "access"); field "answer" (Variant "access_answer"); field "note" String ] };
        { kind = "trust.grant"; about = "Trust this folder to run these commands."; fields = [ field "runs" (List String) ] };
        { kind = "trust.review"; about = "Review what trusting this folder would let run."; fields = [ field "session" (Option (Variant "session_ref")) ] };
        { kind = "run.answer"; about = "Answer whether a command may run."; fields = [ field "ask" (Id "decision"); field "answer" (Variant "run_reply") ] };
        { kind = "capability.answer"; about = "Answer a capability an agent asked for."; fields = [ field "ask" (Id "decision"); field "answer" (Variant "capability_reply") ] };
        { kind = "evidence.export"; about = "Export the evidence of a scope."; fields = [ field "scope" (Variant "evidence_scope") ] };
        { kind = "presence.read"; about = "Who is here now: each person, the screen and the chat they look at, and the chat they are typing in."; fields = [] };
        {
          kind = "presence.typing"; about = "Show yourself typing in a chat (its key, as presence names it), or stop; it lapses by itself 4 s after you last say it.";
          fields = [ field "state" (Variant "typing_state") ];
        };
        { kind = "queue.list"; about = "The messages waiting in a chat's queue, in the order they will be sent."; fields = [ field "session" (Variant "session_ref") ] };
        { kind = "queue.raise"; about = "Move a queued message one place up in its chat's queue."; fields = [ field "session" (Variant "session_ref"); field "number" Int ] };
        { kind = "queue.send"; about = "Send a queued message now, without waiting for the turn to end."; fields = [ field "session" (Variant "session_ref"); field "number" Int ] };
        { kind = "queue.remove"; about = "Take a message out of its chat's queue."; fields = [ field "session" (Variant "session_ref"); field "number" Int ] };
        { kind = "spend.read"; about = "What a room's agents spent, by who pays and which agent: tokens and cost."; fields = [ field "conversation" (Id "conversation") ] };
        { kind = "plan.read"; about = "A room's plan: each task, open or held by an agent with its lease, and the next lease."; fields = [ field "conversation" (Id "conversation") ] };
        { kind = "plan.write"; about = "Write a task into a room's plan."; fields = [ field "conversation" (Id "conversation"); field "title" String ] };
        {
          kind = "plan.retitle"; about = "Retitle a task of a room's plan.";
          fields = [ field "conversation" (Id "conversation"); field "task" Int; field "title" String ];
        };
        {
          kind = "plan.give"; about = "Give a task of a room's plan to an agent: an open one, or a held one by the lease you saw.";
          fields = [ field "conversation" (Id "conversation"); field "task" Int; field "agent" String; field "lease" (Option Int) ];
        };
        { kind = "browser.look"; about = "Wait for the next frame of the project's shared browser after this sequence number."; fields = [ field "after" Int ] };
        { kind = "browser.fit"; about = "Lay the shared browser's page out for a window of this size; everyone else sees it scaled into theirs."; fields = [ field "width" Int; field "height" Int ] };
        { kind = "browser.open"; about = "Open an address in the project's shared browser."; fields = [ field "url" String ] };
        { kind = "browser.input"; about = "Press, move, scroll or type on the shared browser's page, taking it from the agent."; fields = [ field "input" (Variant "browser_input") ] };
        { kind = "browser.go"; about = "Go back, forward or reload in the shared browser."; fields = [ field "go" (Variant "browser_go") ] };
        { kind = "browser.copy"; about = "Read the text selected on the shared browser's page, and take it out of its field when cut."; fields = [ field "take" (Variant "browser_take") ] };
        { kind = "browser.hand_back"; about = "Hand the shared browser back to the agent that was driving it."; fields = [] };
        { kind = "browser.hover"; about = "Share where your pointer is on the shared browser's page and learn what is under it."; fields = [ field "x" Float; field "y" Float; field "aim" (Variant "browser_aim") ] };
        { kind = "browser.pick"; about = "Pick an element or a region of the shared browser's page: its selector, HTML, styles, crop and source."; fields = [ field "at" (Variant "browser_at") ] };
        {
          kind = "browser.pin"; about = "Pin the last pick on the page with words and send it to a chat.";
          fields =
            [ field "words" String; field "parts" (List (Variant "browser_part")); field "session" (Variant "session_ref"); field "addressed" (Option String) ];
        };
        { kind = "browser.resolve"; about = "Resolve a pin on the shared browser's page."; fields = [ field "pin" Int ] };
        { kind = "browser.logs"; about = "Read the shared browser's console, network requests and signed-in sites."; fields = [] };
        { kind = "browser.pins"; about = "Read every pin put on the shared browser's pages, with who resolved it."; fields = [] };
        { kind = "browser.forget"; about = "Sign the shared browser out of one site, or of every site."; fields = [ field "origin" (Option String) ] };
      ];
    replies =
      [
        { kind = "problem"; fields = [ field "problem" (Variant "problem") ] };
        { kind = "info"; fields = [ field "info" (Variant "info") ] };
        { kind = "file.listed"; fields = [ field "query" String; field "paths" (List String) ] };
        { kind = "trust.asked"; fields = [ field "runs" (List String); field "folder" (Option String) ] };
        { kind = "dictation.offered"; fields = [ field "offer" (Variant "dictation_offer") ] };
        { kind = "dictation.heard"; fields = [ field "take" String; field "text" String; field "stage" (Variant "dictation_stage") ] };
        {
          kind = "file.opened";
          fields = [ field "path" String; field "text" String; field "version" String; field "access" (Variant "file_access") ];
        };
        { kind = "tool.answered"; fields = [ field "call" String; field "result" Json ] };
        { kind = "tool.refused"; fields = [ field "call" String; field "problem" (Variant "problem") ] };
        {
          kind = "person.admitted";
          fields =
            [ field "person" (Id "person"); field "name" String; field "colour" String; field "role" (Variant "role") ];
        };
        {
          kind = "editor.open";
          fields =
            [ field "path" String; field "line" (Option Int); field "column" (Option Int); field "changes" (Option (Variant "baseline")) ];
        };
        {
          kind = "invite.minted";
          fields =
            [
              field "person" (Id "person");
              field "name" String;
              field "link" String;
              field "invite" String;
              field "role" (Variant "team_role");
              field "expires" Int;
              field "scope" (Option (Variant "invite_scope"));
              field "company" (Option String);
            ];
        };
        {
          kind = "member.admitted";
          fields =
            [
              field "person" String;
              field "name" String;
              field "role" (Variant "team_role");
              field "seat" (Variant "seat");
              field "rights" (List String);
              field "github" (Option String);
              field "invitation" (Option (Record "invitation"));
            ];
        };
        { kind = "pairing.asks"; fields = [ field "asks" (List (Record "phone_ask")) ] };
        {
          kind = "pairing.minted";
          fields =
            [
              field "pairing" String;
              field "code" String;
              field "link" String;
              field "qr" String;
              field "lifetime" Int;
              field "reach" (Variant "reach");
            ];
        };
        { kind = "cloud.signed_in"; fields = [ field "name" String; field "device" String; field "beside" (Option String) ] };
        { kind = "cloud.signing_in"; fields = [ field "code" String; field "left" Int ] };
        { kind = "source.changed"; fields = [ field "source" String; field "value" Json ] };
        { kind = "auto.viewed"; fields = [ field "call" String; field "tree" Json ] };
        {
          kind = "display.frame";
          fields = [ field "surface" (Id "widget"); field "version" Int; field "base" Int; field "edits" Json ];
        };
        { kind = "conversation.started"; fields = [ field "conversation" (Id "conversation"); field "turn" String ] };
        { kind = "chat.opened"; fields = [ field "session" (Variant "session_ref") ] };
        {
          kind = "room.offered";
          fields = [ field "conversation" (Id "conversation"); field "device" (Option String); field "offers" (List (Record "agent_offer")); field "rules" (Variant "room_agents") ];
        };
        {
          kind = "model.settings_read";
          fields =
            [
              field "settings" (Record "project_models");
              field "session" (Option (Variant "session_ref"));
              field "choice" (Option (Variant "configured_model"));
              field "actions" (Option (List (Variant "provider_action")));
              field "agents" (List (Record "callable_agent"));
            ];
        };
        { kind = "model.configured"; fields = [ field "settings" (Record "project_models"); field "actions" (Option (List (Variant "provider_action"))) ] };
        {
          kind = "chat.model_changed";
          fields = [ field "session" (Variant "session_ref"); field "choice" (Option (Variant "configured_model")) ];
        };
        { kind = "model.settings_refused"; fields = [ field "reason" String ] };
        { kind = "conversation.recorded"; fields = [ field "conversation" (Id "conversation"); field "event" Json ] };
        { kind = "arrangement.loaded"; fields = [ field "sheets" (List (Record "layout_sheet")); field "documents" (Option (Record "tab_documents")) ] };
        { kind = "layout.saved"; fields = [ field "pack" String; field "name" String; field "path" String ] };
        { kind = "question.looked"; fields = [ field "question" (Id "question"); field "commands" (List (Record "live_command")) ] };
        { kind = "presence.listed"; fields = [ field "people" (List (Record "presence_person")) ] };
        { kind = "queue.listed"; fields = [ field "session" (Variant "session_ref"); field "queued" (List (Record "queued_chat_message")) ] };
        { kind = "spend.listed"; fields = [ field "conversation" (Id "conversation"); field "spent" (List (Record "spend_line")) ] };
        { kind = "plan.listed"; fields = [ field "conversation" (Id "conversation"); field "tasks" (List (Record "room_task")); field "next_lease" Int ] };
        { kind = "plan.changed"; fields = [ field "conversation" (Id "conversation"); field "task" Int; field "lease" (Option Int) ] };
        {
          kind = "browser.frame";
          fields =
            [
              field "project" (Option String);
              field "seq" Int;
              field "image" (Option String);
              field "width" Int;
              field "height" Int;
              field "url" String;
              field "title" String;
              field "driver" (Variant "browser_driver");
              field "pointers" (List (Record "browser_pointer"));
              field "marks" (List (Record "browser_mark"));
              field "pins" Int;
              field "console" Int;
              field "network" Int;
            ];
        };
        { kind = "browser.hit"; fields = [ field "outline" (Option (Record "browser_outline")) ] };
        { kind = "browser.copied"; fields = [ field "text" String ] };
        { kind = "browser.picked"; fields = [ field "pick" (Record "page_pick") ] };
        { kind = "browser.pinned_all"; fields = [ field "project" (Option String); field "pins" (List (Record "page_pinned")) ] };
        {
          kind = "browser.logged";
          fields = [ field "console" (List (Record "browser_line")); field "network" (List (Record "browser_request")); field "sites" (List (Record "browser_site")) ];
        };
      ];
  }
