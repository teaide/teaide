open Jsonkit.Primitives

type login = { login : string option [@option] } [@@deriving of_json]

module Scim = struct
  type user = {
    schemas : string list;
    id : string;
    user_name : string; [@key "userName"]
    display_name : string; [@key "displayName"]
    active : bool;
  }
  [@@deriving to_json]
  type user_list = { schemas : string list; total_results : int [@key "totalResults"]; resources : user list [@key "Resources"] } [@@deriving to_json]
  type failure = { detail : string } [@@deriving to_json]

  module Path = struct
    type t = Unspecified | Specified of Yojson.Basic.t
    let of_json json = Specified json
  end

  type operation = { path : Path.t; [@default Path.Unspecified] value : Derived.Foreign.t option [@option] } [@@deriving of_json]
  type update = { operations : Derived.Foreign.t Derived.Sifted.t option [@key "Operations"] [@option] } [@@deriving of_json]
  type activity = { active : Derived.Foreign.t option [@option] } [@@deriving of_json]

  type verb = Get [@name "GET"] | Delete [@name "DELETE"] | Patch [@name "PATCH"] | Put [@name "PUT"] [@@deriving of_json] [@@compact_variants]

  let ended said =
    let spoken = Option.bind (Result.to_option (Derived.Foreign.read string_of_json said)) (fun word -> bool_of_string_opt (String.lowercase_ascii word)) in
    Option.bind (Option.fold ~none:spoken ~some:Option.some (Result.to_option (Derived.Foreign.read bool_of_json said))) (function
      | false -> Some `Deactivate
      | true -> None)

  let ended_in body = match Derived.Foreign.read activity_of_json body with Ok { active } -> Option.bind active ended | Error _ -> None
end

type carry = {
  diff : Protocol.command -> (unit, Protocol.problem) result Lwt.t;
  layer : Protocol.proposal_id -> [ `Accept | `Decline ] -> (unit, Protocol.problem) result;
  access : by:string -> Protocol.access_id -> Protocol.access_answer -> note:string -> (unit, Protocol.problem) result;
}

let viewer ~door (member : Team.Member.t) =
  if Team.Handle.compare member.profile.handle (Team.Door.owner door).profile.handle = 0 then Layers.Stack.Owner
  else Layers.Stack.Member { handle = Team.Handle.to_string member.profile.handle; layer = member.profile.layer }

let viewers ~door () =
  let owner = (Team.Door.owner door).profile.handle in
  List.filter_map
    (function
      | Team.Roster.Active (member : Team.Member.t) when Team.Handle.compare member.profile.handle owner <> 0 ->
          Some (Layers.Stack.Member { handle = Team.Handle.to_string member.profile.handle; layer = member.profile.layer })
      | Active _ | Departed _ -> None)
    (Team.Roster.entries (Team.Door.roster door))

let layers ~config ~door member = Layers.Stack.folder ~config (viewer ~door member)

let surface ~door member =
  match viewer ~door member with
  | Layers.Stack.Owner -> Fun.id
  | Member _ as viewer ->
      let suffix = Layers.Stack.suffix viewer in
      fun name -> if String.ends_with ~suffix:"Workspace" name then name ^ suffix else name

let team log ~session ~project ~config ~door ~veil hub ~pulls carry : Listener.team =
  let open Lwt.Syntax in
  let vault = Team.Door.vault door in
  let org = Team.Door.org door in
  let owners_of =
    let file =
      List.find_opt Sys.file_exists (List.map (Filename.concat project) [ Filename.concat ".github" "CODEOWNERS"; "CODEOWNERS"; Filename.concat "docs" "CODEOWNERS" ])
    in
    fun () ->
      let rules = Option.map (fun path -> Team.Codeowners.parse (In_channel.with_open_bin path In_channel.input_all)) file in
      fun path ->
        Option.fold ~none:[] ~some:(fun (rule : Team.Codeowners.rule) -> List.map Team.Codeowners.Owner.to_string rule.owners) (Option.bind rules (fun rules -> Team.Codeowners.owners rules path))
  in
  let stands_for handle owners =
    match (Team.Roster.find (Team.Door.roster door) handle, Team.Handle.compare handle (Team.Door.owner door).profile.handle) with
    | Some (Team.Roster.Active member), _ -> Team.Member.stands_for member owners
    | (Some (Departed _) | None), 0 -> Team.Member.stands_for (Team.Door.owner door) owners
    | (Some (Departed _) | None), _ -> []
  in
  let facts (item : Team.Review.Item.t) : Team.Policy.facts =
    let events = Log.since log 0 in
    match item with
    | Diff diff ->
        let staged =
          List.find_map (fun (event : Protocol.event) -> match event.body with Diff_staged staged when staged.diff = diff -> Some (staged.author, staged.hunks) | _ -> None) events
        in
        let goal agent = List.find_map (fun (event : Protocol.event) -> match event.body with Agent_spawned spawned when spawned.agent = agent -> Some spawned.goal | _ -> None) events in
        let asker goal = List.find_map (fun (event : Protocol.event) -> match event.body with Goal_asked asked when asked.goal = goal -> Result.to_option (Team.Handle.of_string asked.by) | _ -> None) events in
        {
          paths = Option.fold ~none:[] ~some:(fun (_, hunks) -> List.sort_uniq String.compare (List.map (fun (hunk : Protocol.hunk) -> hunk.file) hunks)) staged;
          asker = Option.bind staged (fun (author, _) -> match author with Protocol.By_agent agent -> Option.bind (goal agent) asker | By_person | By_widget _ | By_question _ -> None);
        }
    | Pull { pull; _ } ->
        let item = Inbox.Queue.find (Inbox.Queue.of_events events) pull in
        {
          paths = Option.fold ~none:[] ~some:(fun (item : Inbox.Queue.item) -> List.map (fun (file : Protocol.pull_file) -> file.path) item.snapshot.files) item;
          asker =
            Option.bind item (fun (item : Inbox.Queue.item) ->
                Option.map (fun (member : Team.Member.t) -> member.profile.handle) (Option.bind item.snapshot.asked_by (Team.Roster.by_login (Team.Door.roster door))));
        }
    | Layer _ | Access _ -> { paths = []; asker = None }
  in
  let desk =
    Team.Desk.create log ~session
      {
        accept =
          (function
          | Diff diff -> carry.diff (Diff_accept { diff })
          | Layer proposal -> Lwt.return (carry.layer proposal `Accept)
          | Access _ | Pull _ -> Lwt.return_ok ());
        ask_changes =
          (fun item ~note ->
            match item with
            | Diff diff -> carry.diff (Diff_return { diff; note })
            | Layer proposal -> Lwt.return (carry.layer proposal `Decline)
            | Access _ | Pull _ -> Lwt.return_ok ());
      }
  in
  let ruled (permit : Team.Permit.t) item verdict =
    let policy =
      match item with
      | Team.Review.Item.Diff _ | Pull _ -> Result.value ~default:Team.Policy.default (Team.Policy.read ~folder:org)
      | Layer _ | Access _ -> Team.Policy.default
    in
    let need = Team.Policy.need policy ~owners_of:(owners_of ()) (facts item) in
    Lwt.map
      (Result.map (fun standing -> Protocol.Ruling_recorded { item = Team.Review.Item.to_protocol item; standing = Team.Policy.to_protocol standing }))
      (Team.Desk.rule desk permit ~need ~stands_for item verdict)
  in
  let judge (permit : Team.Permit.t) (command : Protocol.command) =
    let member = permit.member in
    let handle = Team.Handle.to_string member.profile.handle in
    match command with
    | Diff_accept { diff } -> ruled permit (Diff diff) Approve
    | Diff_return { diff; note } -> ruled permit (Diff diff) (Ask_changes note)
    | Layer_accept { proposal } -> ruled permit (Layer proposal) Approve
    | Layer_decline { proposal } -> ruled permit (Layer proposal) (Ask_changes "")
    | Access_answer { access; answer; note } ->
        let* recorded = ruled permit (Access access) (match answer with Allow_access -> Approve | Deny_access -> Ask_changes note) in
        Lwt.return (Result.bind recorded (fun info -> Result.map (fun () -> info) (carry.access ~by:handle access answer ~note)))
    | Pull_rule { pull; ruling } -> (
        let* token = Team.Vault.find vault ("github:" ^ handle) in
        let identity =
          match (token, Team.Handle.compare member.profile.handle (Team.Door.owner door).profile.handle) with
          | Ok (Some token), _ -> Some (Inbox.Pulls.Token token)
          | (Ok None | Error (`Vault _)), 0 -> Some Inbox.Pulls.Owners_integration
          | (Ok None | Error (`Vault _)), _ -> None
        in
        match identity with
        | None -> Lwt.return_error (Protocol.Github_not_connected { person = handle })
        | Some identity -> (
            let revision =
              Option.map (fun (item : Inbox.Queue.item) -> item.snapshot.revision) (Inbox.Queue.find (Inbox.Queue.of_events (Log.since log 0)) pull)
            in
            let* written = Inbox.Pulls.rule pulls ~by:(Protocol.Person_id handle) ~name:member.profile.name ~identity pull ruling in
            match (written, ruling, revision) with
            | Error problem, _, _ -> Lwt.return_error problem
            | Ok (), Comment_pull _, _ | Ok (), _, None -> Lwt.return_ok (Protocol.Ruling_written { pull })
            | Ok (), Approve_pull, Some revision -> ruled permit (Pull { pull; revision }) Approve
            | Ok (), Ask_changes { note }, Some revision -> ruled permit (Pull { pull; revision }) (Ask_changes note)))
    | _ -> Lwt.return_error (Protocol.Wrong_channel { kind = "ruling" })
  in
  let github (member : Team.Member.t) ~token =
    let handle = Team.Handle.to_string member.profile.handle in
    match String.trim token with
    | "" -> Lwt.return_error Protocol.Github_token_empty
    | token -> (
        let* me = Integration.Hub.call_as hub ~integration:"github" ~secret:("GITHUB_PERSONAL_ACCESS_TOKEN", token) ~tool:"get_me" (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t) in
        match me with
        | Error error -> Lwt.return_error (Integration.Hub.problem ~integration:"github" ~tool:"get_me" error)
        | Ok answer -> (
            let login = match Derived.read login_of_json answer with Ok { login } -> Option.value ~default:"" login | Error _ -> "" in
            let* stored = Team.Vault.store vault ("github:" ^ handle) token in
            match (stored, Team.Door.github door member.profile.handle ~login) with
            | Error (`Vault (Team.Vault.Unavailable report)), _ -> Lwt.return_error (Protocol.Secret_unsaved { report })
            | Ok (), Error (`Door (Team.Door.Unwritable { path; report })) -> Lwt.return_error (Protocol.Roster_unwritten { path; report })
            | Ok (), (Ok () | Error (`Door (Team.Door.Unknown_invite _ | Departed _ | Not_permitted _ | Outside_not_allowed | Above_inviter _))) ->
                ignore (Log.append log ~session (Github_connected { person = handle; login }));
                Lwt.return_ok login))
  in
  let sso = Team.Sso.create () in
  let page status ?(headers = []) body : Listener.page = { status; headers; body } in
  let html title text =
    page Status.Success
      ~headers:[ ("Content-Type", "text/html; charset=utf-8") ]
      (Printf.sprintf "<!doctype html><meta charset=utf-8><title>%s</title><body style=\"font-family:sans-serif;padding:2rem\"><h1>%s</h1><p>%s</p>" title title text)
  in
  let refused reason = html "Sign-in refused" reason in
  let decoded text =
    let buffer = Buffer.create (String.length text) in
    let rec go at =
      if at < String.length text then
        match text.[at] with
        | '%' when at + 2 < String.length text -> (
            match int_of_string_opt ("0x" ^ String.sub text (at + 1) 2) with
            | Some code ->
                Buffer.add_char buffer (Char.chr code);
                go (at + 3)
            | None ->
                Buffer.add_char buffer '%';
                go (at + 1))
        | '+' ->
            Buffer.add_char buffer ' ';
            go (at + 1)
        | c ->
            Buffer.add_char buffer c;
            go (at + 1)
    in
    go 0;
    Buffer.contents buffer in
  let web ~origin (call : Listener.call) =
    let query name = Option.map decoded (List.assoc_opt name call.query) in
    match (call.meth, String.split_on_char '/' call.path) with
    | "GET", [ ""; "sso"; "start" ] -> (
        match Team.Sso.read ~folder:org with
        | Ok None -> Lwt.return_some (refused "Single sign-on is not set up for this organization (sso.json).")
        | Error (`Sso _) -> Lwt.return_some (refused "The organization's sso.json does not read.")
        | Ok (Some config) ->
            let entropy = In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel 64)) in
            Lwt.map
              (function
                | Ok url -> Some (page Status.Found ~headers:[ ("Location", url) ] "")
                | Error (`Sso _) -> Some (refused "The identity provider did not answer its discovery document."))
              (Team.Sso.start sso config ~redirect:(origin ^ "/sso/callback") ~now:(Unix.gettimeofday ()) ~entropy))
    | "GET", [ ""; "sso"; "callback" ] -> (
        match (Team.Sso.read ~folder:org, query "state", query "code") with
        | Ok (Some config), Some state, Some code -> (
            let* secret = Team.Vault.find vault "sso-client" in
            match secret with
            | Error (`Vault _) | Ok None -> Lwt.return_some (refused "The organization's client secret is not in the vault.")
            | Ok (Some secret) -> (
                let* claims = Team.Sso.finish sso config ~secret ~state ~code ~now:(Unix.gettimeofday ()) in
                match claims with
                | Error (`Sso error) ->
                    Lwt.return_some
                      (refused
                         (match error with
                         | Unknown_state -> "This sign-in was not started here, or took longer than ten minutes."
                         | Exchange_failed _ -> "The identity provider did not give a token for the code."
                         | Bad_signature | Malformed_token | Wrong_algorithm _ -> "The identity token is not signed as agreed."
                         | Wrong_issuer _ | Wrong_audience -> "The identity token is for another issuer or client."
                         | Expired -> "The identity token has expired."
                         | Wrong_nonce -> "The identity token does not answer this sign-in."
                         | Unverified_email -> "The identity provider has not verified your email address."
                         | No_role _ | Unreadable_config _ | Undiscovered _ -> "The sign-in could not be completed."))
                | Ok claims -> (
                    match Team.Sso.role config claims.groups with
                    | None -> Lwt.return_some (refused "None of your groups at the identity provider gives a role in this organization.")
                    | Some role -> (
                        match Team.Door.sign_in door claims role ~issuer:config.issuer with
                        | Ok (_, token) -> Lwt.return_some (page Status.Found ~headers:[ ("Location", "/?token=" ^ token) ] "")
                        | Error (`Door (Team.Door.Departed _)) -> Lwt.return_some (refused "This person was deprovisioned.")
                        | Error (`Door (Team.Door.Unwritable _ | Unknown_invite _ | Not_permitted _ | Outside_not_allowed | Above_inviter _)) -> Lwt.return_some (refused "The roster could not be written.")))))
        | _ -> Lwt.return_some (refused "The sign-in did not come back with a code."))
    | meth, "" :: "scim" :: "v2" :: "Users" :: rest -> (
        let* expected = Team.Vault.find vault "scim" in
        let bearer = Option.bind (List.find_map (function "authorization", value -> Some value | _ -> None) call.headers) (fun header -> if String.starts_with ~prefix:"Bearer " header then Some (String.sub header 7 (String.length header - 7)) else None) in
        let json status body = page status ~headers:[ ("Content-Type", "application/scim+json") ] (Yojson.Safe.to_string body) in
        let user entry =
          let (member : Team.Member.t), active = match entry with Team.Roster.Active member -> (member, true) | Departed member -> (member, false) in
          {
            Scim.schemas = [ "urn:ietf:params:scim:schemas:core:2.0:User" ];
            id = Team.Handle.to_string member.profile.handle;
            user_name = member.profile.email;
            display_name = member.profile.name;
            active;
          }
        in
        let described entry = (Scim.user_to_json (user entry) :> Yojson.Safe.t) in
        let detail text = (Scim.failure_to_json { detail = text } :> Yojson.Safe.t) in
        match (expected, bearer) with
        | Ok (Some expected), Some given when Eqaf.equal expected given -> (
            let roster = Team.Door.roster door in
            let found id = Option.bind (Result.to_option (Team.Handle.of_string id)) (Team.Roster.find roster) in
            let gone id =
              match Team.Handle.of_string id with
              | Error _ -> Lwt.return_some (json Status.Not_found (detail "no such user"))
              | Ok handle -> (
                  match Team.Door.depart door ~by:"scim" handle with
                  | Ok () -> Lwt.return_some (json Status.Success (Option.fold ~none:`Null ~some:described (Team.Roster.find (Team.Door.roster door) handle)))
                  | Error (`Door (Team.Door.Departed _)) -> Lwt.return_some (json Status.Not_found (detail "no such user"))
                  | Error (`Door (Team.Door.Unwritable { report; _ })) -> Lwt.return_some (json Status.Internal_error (detail report))
                  | Error (`Door (Team.Door.Unknown_invite _ | Not_permitted _ | Outside_not_allowed | Above_inviter _)) -> Lwt.return_some (json Status.Internal_error `Null))
            in
            match (Derived.Word.read Scim.verb_of_json meth, rest) with
            | Some Get, [] ->
                let wanted =
                  Option.bind (query "filter") (fun filter ->
                      match String.split_on_char '"' filter with _ :: value :: _ -> Some (String.lowercase_ascii value) | _ -> None)
                in
                let listed =
                  List.filter
                    (fun entry ->
                      let (member : Team.Member.t) = match entry with Team.Roster.Active member | Departed member -> member in
                      Option.fold ~none:true ~some:(fun value -> value = String.lowercase_ascii member.profile.email || value = Team.Handle.to_string member.profile.handle) wanted)
                    (Team.Roster.entries roster)
                in
                Lwt.return_some
                  (json Status.Success
                     (Scim.user_list_to_json
                        { schemas = [ "urn:ietf:params:scim:api:messages:2.0:ListResponse" ]; total_results = List.length listed; resources = List.map user listed }
                      :> Yojson.Safe.t))

            | Some Get, [ id ] -> Lwt.return_some (Option.fold ~none:(json Status.Not_found (detail "no such user")) ~some:(fun entry -> json Status.Success (described entry)) (found id))
            | Some Delete, [ id ] -> gone id
            | Some ((Patch | Put) as verb), [ id ] -> (
                let change =
                  match (verb, Derived.parsed Scim.update_of_json call.body) with
                  | Scim.Put, _ -> Option.bind (Result.to_option (Derived.parsed Derived.Foreign.of_json call.body)) Scim.ended_in
                  | _, Ok { operations = Some (Derived.Sifted.Sifted operations) } ->
                      List.find_map
                        (fun operation ->
                          match Derived.Foreign.read Scim.operation_of_json operation with
                          | Ok { path = Specified (`String "active"); value = Some value } -> Scim.ended value
                          | Ok { path = Unspecified; value = Some value } -> Scim.ended_in value
                          | Ok _ | Error _ -> None)
                        operations
                  | _, (Ok _ | Error _) -> None
                in
                match (change, found id) with
                | Some `Deactivate, Some _ -> gone id
                | None, Some entry -> Lwt.return_some (json Status.Success (described entry))
                | _, None -> Lwt.return_some (json Status.Not_found (detail "no such user")))
            | _ -> Lwt.return_some (json Status.Method_not_allowed `Null))
        | _ -> Lwt.return_some (json Status.Unauthorized (detail "a bearer token is required")))
    | _ -> Lwt.return_none
  in
  { door; judge; github; layers = layers ~config ~door; surface = surface ~door; web; veil }
