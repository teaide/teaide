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

(** A named record used inside payloads. *)
type record = { name : string; fields : field list }

(** One case of a variant: its wire tag, its constructor name, and what it carries. *)
type case = { tag : string; constructor : string; carries : ty option }

(** A named sum type used inside payloads. *)
type variant = { name : string; cases : case list }

(** Everything the generator emits. [replies] go to one client and are never logged. *)
type t = {
  ids : string list;
  records : record list;
  variants : variant list;
  events : message list;
  commands : message list;
  replies : message list;
}

let protocol =
  let field name ty = { name; ty } in
  {
    ids = [ "session"; "goal"; "agent"; "diff"; "decision"; "widget" ];
    records =
      [ { name = "hunk"; fields = [ field "file" String; field "before" String; field "after" String ] } ];
    variants =
      [
        {
          name = "author";
          cases =
            [
              { tag = "agent"; constructor = "by_agent"; carries = Some (Id "agent") };
              { tag = "person"; constructor = "by_person"; carries = None };
            ];
        };
        {
          name = "widget_rejection";
          cases =
            [
              { tag = "name_invalid"; constructor = "name_invalid"; carries = None };
              { tag = "name_taken"; constructor = "name_taken"; carries = None };
              { tag = "exists"; constructor = "widget_exists"; carries = None };
              { tag = "no_integration"; constructor = "no_integration"; carries = None };
              { tag = "not_connected"; constructor = "not_connected"; carries = None };
              { tag = "no_tool"; constructor = "no_tool"; carries = None };
              { tag = "no_source"; constructor = "no_source"; carries = None };
              { tag = "unwritable"; constructor = "unwritable"; carries = None };
            ];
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
            ];
        };
        {
          kind = "agent.step";
          fields = [ field "agent" (Id "agent"); field "step" Int; field "description" String ];
        };
        { kind = "agent.finished"; fields = [ field "agent" (Id "agent"); field "summary" String ] };
        { kind = "agent.failed"; fields = [ field "agent" (Id "agent"); field "reason" String ] };
        {
          kind = "budget.tick";
          fields =
            [ field "agent" (Id "agent"); field "input_tokens" Int; field "output_tokens" Int ];
        };
        {
          kind = "diff.staged";
          fields =
            [
              field "diff" (Id "diff");
              field "author" (Variant "author");
              field "claim" String;
              field "hunks" (List (Record "hunk"));
            ];
        };
        { kind = "diff.accepted"; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.returned"; fields = [ field "diff" (Id "diff"); field "note" String ] };
        {
          kind = "decision.asked";
          fields =
            [
              field "decision" (Id "decision");
              field "agent" (Id "agent");
              field "question" String;
              field "options" (List String);
            ];
        };
        {
          kind = "decision.answered";
          fields = [ field "decision" (Id "decision"); field "choice" String ];
        };
        {
          kind = "widget.installed";
          fields = [ field "widget" (Id "widget"); field "title" String; field "source" String ];
        };
        { kind = "widget.failed"; fields = [ field "widget" (Id "widget"); field "report" String ] };
        { kind = "widget.tree"; fields = [ field "widget" (Id "widget"); field "tree" Json ] };
        {
          kind = "widget.patch";
          fields = [ field "widget" (Id "widget"); field "version" Int; field "edits" Json ];
        };
      ];
    commands =
      [
        { kind = "input.submit"; fields = [ field "text" String ] };
        { kind = "log.since"; fields = [ field "seq" Int ] };
        { kind = "diff.accept"; fields = [ field "diff" (Id "diff") ] };
        { kind = "diff.return"; fields = [ field "diff" (Id "diff"); field "note" String ] };
        {
          kind = "decision.answer";
          fields = [ field "decision" (Id "decision"); field "choice" String ];
        };
        { kind = "file.list"; fields = [ field "query" String ] };
        { kind = "file.open"; fields = [ field "path" String ] };
        {
          kind = "file.save";
          fields = [ field "path" String; field "base" String; field "text" String ];
        };
        { kind = "file.external"; fields = [ field "path" String ] };
        {
          kind = "widget.event";
          fields = [ field "widget" (Id "widget"); field "path" Json; field "text" (Option String) ];
        };
        {
          kind = "tool.call";
          fields =
            [ field "call" String; field "integration" String; field "tool" String; field "arguments" Json ];
        };
        {
          kind = "widget.create";
          fields =
            [
              field "name" (Option String);
              field "integration" String;
              field "tool" String;
              field "arguments" Json;
            ];
        };
        { kind = "widget.create_from_bus"; fields = [ field "name" (Option String); field "source" String ] };
      ];
    replies =
      [
        { kind = "notice"; fields = [ field "text" String ] };
        { kind = "file.listed"; fields = [ field "query" String; field "paths" (List String) ] };
        {
          kind = "file.opened";
          fields = [ field "path" String; field "text" String; field "version" String ];
        };
        { kind = "tool.answered"; fields = [ field "call" String; field "result" Json ] };
        { kind = "tool.refused"; fields = [ field "call" String; field "reason" String ] };
        { kind = "widget.created"; fields = [ field "widget" (Id "widget") ] };
        { kind = "widget.rejected"; fields = [ field "reason" (Variant "widget_rejection") ] };
      ];
  }
