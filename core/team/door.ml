type way = Straight | Through_cloud
type entry = Launch | By_invite of Invite.t | By_sso of string

type error =
  | Unwritable of { path : string; report : string }
  | Unknown_invite of string
  | Departed of Handle.t
  | Not_permitted of Right.t
  | Outside_not_allowed
  | Above_inviter of { role : Role.t; inviter : Role.t }

type t = {
  log : Log.t;
  session : Protocol.session_id;
  org : string;
  invites : string;
  vault : Vault.t;
  profile : Member.profile;
  mutable book : Invite.book;
  mutable only : Cloud_wire.Domain.t option;
  sessions : (string, Handle.t * string) Hashtbl.t;
  welcomed : (string, unit) Hashtbl.t;
  changed : (Handle.t * string option) Lwt_condition.t;
}

let random length = In_channel.with_open_bin "/dev/urandom" (fun channel -> Option.get (In_channel.really_input_string channel length))

let create log ~session ~project ~org ~owner =
  let invites = List.fold_left Filename.concat project [ ".teaide"; "team"; "invites.json" ] in
  {
    log;
    session;
    org;
    invites;
    vault = Vault.of_env ~project;
    profile = owner;
    book = Result.value ~default:Invite.empty (Invite.read ~path:invites);
    only = None;
    sessions = Hashtbl.create 4;
    welcomed = Hashtbl.create 4;
    changed = Lwt_condition.create ();
  }

let org t = t.org
let vault t = t.vault
let roster t = Roster.read ~folder:t.org
let append t body = ignore (Log.append t.log ~session:t.session body)

let owner t =
  match Roster.find (roster t) t.profile.handle with
  | Some (Active member) when member.role = Approver -> member
  | Some (Active member | Departed member) -> Member.seated member.profile Approver
  | None -> Member.seated t.profile Approver

let admitting t ~way (invite : Invite.t) =
  match (invite.audience, way, t.only) with
  | Company { domain; _ }, Through_cloud, Some only when Cloud_wire.Domain.equal domain only -> Some invite
  | Company _, Through_cloud, None | Anyone, (Straight | Through_cloud), None -> Some invite
  | Company _, Straight, _ | Company _, Through_cloud, Some _ | Anyone, _, Some _ -> None

let enter t ~way token =
  let now = Unix.gettimeofday () in
  let welcome key (member : Member.t) entry =
    if not (Hashtbl.mem t.welcomed key) then begin
      Hashtbl.replace t.welcomed key ();
      append t (Member_signed_in { person = Handle.to_string member.profile.handle; name = member.profile.name; role = Role.to_protocol member.role; entry })
    end
  in
  match Invite.Code.of_string token with
  | Ok code -> (
      match Invite.admit t.book ~now code with
      | Ok invite ->
          Option.bind (admitting t ~way invite) (fun invite -> Result.to_option (Roster.admit (roster t) invite.handle))
          |> Option.map (fun member ->
                 welcome ("invite:" ^ invite.id) member (Entered_invite { invite = invite.id });
                 (member, By_invite invite))
      | Error (`Invite _) -> None)
  | Error (`Code _) ->
      Option.bind (Hashtbl.find_opt t.sessions token) (fun (handle, issuer) ->
          Option.map (fun member -> (member, By_sso issuer)) (Result.to_option (Roster.admit (roster t) handle)))

let lapsed t token =
  Option.bind (Result.to_option (Invite.Code.of_string token)) (fun code ->
      match Invite.admit t.book ~now:(Unix.gettimeofday ()) code with
      | Error (`Invite (Invite.Expired_invite invite | Invite.Revoked_invite invite)) -> Some invite
      | Ok _ | Error (`Invite Invite.Unknown_invite) -> None)

let saved t book =
  match Invite.write ~path:t.invites book with
  | Ok () ->
      t.book <- book;
      Ok ()
  | Error (`Invite (Invite.Unwritable { path; report })) -> Error (`Door (Unwritable { path; report }))
  | Error (`Invite (Invite.Unreadable report)) -> Error (`Door (Unwritable { path = t.invites; report }))

let keep t only =
  match Option.equal Cloud_wire.Domain.equal t.only only with
  | true -> `Same
  | false ->
      t.only <- only;
      let by = (owner t).profile.handle and now = Unix.gettimeofday () in
      let book, ended =
        List.fold_left
          (fun (book, ended) (invite : Invite.t) ->
            match (invite.state, admitting t ~way:Through_cloud invite) with
            | Revoked _, _ | Live, Some _ -> (book, ended)
            | Live, None -> Result.fold ~ok:(fun (book, invite) -> (book, invite :: ended)) ~error:(fun _ -> (book, ended)) (Invite.revoke book ~now ~by invite.id))
          (t.book, []) (Invite.invites t.book)
      in
      (match ended with [] -> () | _ :: _ -> ignore (saved t book));
      List.iter
        (fun (invite : Invite.t) ->
          append t (Invite_revoked { invite = invite.id; by = Handle.to_string by });
          Lwt_condition.broadcast t.changed (invite.handle, Some invite.id))
        ended;
      `Turned

let enrolled t (member : Member.t) =
  let roster = Roster.enrol (roster t) member in
  Result.map_error (fun (`Roster (Roster.Unwritable { path; report })) -> `Door (Unwritable { path; report })) (Roster.write ~folder:t.org roster)

let unclaimed t handle =
  let roster = roster t and owner = (owner t).profile.handle in
  let free candidate = Option.is_none (Roster.find roster candidate) && Handle.compare candidate owner <> 0 in
  let rec from n = if free (Handle.numbered handle n) then Handle.numbered handle n else from (n + 1) in
  if free handle then handle else from 2

let invite t (permit : Permit.t) ~name ~role ~hours ~scope ~audience =
  match (permit, scope) with
  | _ when audience = Invite.Anyone && Option.is_some t.only -> Error (`Door Outside_not_allowed)
  | { right = Invite; member = by }, _ when Role.rank role > Role.rank by.role -> Error (`Door (Above_inviter { role; inviter = by.role }))
  | { right = Invite; member = by }, (Invite.Scope.Project | Chat _) ->
      let open Result.Syntax in
      (try Unix.mkdir (Filename.dirname t.invites) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
      let handle = unclaimed t (Handle.of_name name) in
      let profile = { Member.handle; name; email = ""; team = ""; title = ""; layer = None; github = None } in
      let* () = enrolled t (Member.seated profile role) in
      let book, invite, code =
        Invite.mint t.book ~now:(Unix.gettimeofday ()) ~lifetime:(float_of_int (max 1 hours) *. 3600.) ~by:by.profile.handle ~handle ~name:profile.name ~role ~scope ~audience ~entropy:(random 40)
      in
      let* () = saved t book in
      append t
        (Invite_issued
           {
             invite = invite.id;
             person = Handle.to_string handle;
             name = profile.name;
             role = Role.to_protocol role;
             expires = int_of_float invite.expires;
             by = Handle.to_string by.profile.handle;
             scope = Some (Invite.Scope.to_protocol scope);
           });
      Ok (invite, code)
  | { right; _ }, _ -> Error (`Door (Not_permitted right))

let invites t = Invite.invites t.book
let keyed t ~way id = Option.bind (Result.to_option (Invite.keyed t.book ~now:(Unix.gettimeofday ()) id)) (fun (invite, digest) -> Option.map (fun invite -> (invite, digest)) (admitting t ~way invite))

let revoke t (permit : Permit.t) id =
  match permit with
  | { right = Invite; member = by } -> (
      match Invite.revoke t.book ~now:(Unix.gettimeofday ()) ~by:by.profile.handle id with
      | Error (`Invite _) -> Error (`Door (Unknown_invite id))
      | Ok (book, invite) ->
          Result.map
            (fun () ->
              append t (Invite_revoked { invite = id; by = Handle.to_string by.profile.handle });
              Lwt_condition.broadcast t.changed (invite.handle, Some id))
            (saved t book))
  | { right; _ } -> Error (`Door (Not_permitted right))

let sign_in t (claims : Sso.claims) role ~issuer =
  let roster = roster t in
  let found = Roster.by_email roster claims.email in
  match found with
  | Some (Departed (member : Member.t)) -> Error (`Door (Departed member.profile.handle))
  | Some (Active _) | None ->
      let profile =
        match found with
        | Some (Active member | Departed member) -> { member.profile with name = (match claims.name with "" -> member.profile.name | name -> name) }
        | None -> { Member.handle = unclaimed t (Handle.of_name (match claims.name with "" -> claims.email | name -> name)); name = claims.name; email = claims.email; team = ""; title = ""; layer = None; github = None }
      in
      let member = Member.seated profile role in
      Result.map
        (fun () ->
          let token = "s" ^ String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq (random 32)))) in
          Hashtbl.replace t.sessions token (profile.handle, issuer);
          append t (Member_signed_in { person = Handle.to_string profile.handle; name = profile.name; role = Role.to_protocol role; entry = Entered_sso { issuer } });
          (member, token))
        (enrolled t member)

let depart t ~by handle =
  match Roster.depart (roster t) handle with
  | Error (`Roster _) -> Error (`Door (Departed handle))
  | Ok roster -> (
      match Roster.write ~folder:t.org roster with
      | Error (`Roster (Roster.Unwritable { path; report })) -> Error (`Door (Unwritable { path; report }))
      | Ok () ->
          let owner_handle = (owner t).profile.handle in
          let book, _ = Invite.revoke_person t.book ~now:(Unix.gettimeofday ()) ~by:owner_handle handle in
          Result.map
            (fun () ->
              Hashtbl.filter_map_inplace (fun _ (known, issuer) -> if Handle.compare known handle = 0 then None else Some (known, issuer)) t.sessions;
              append t (Member_departed { person = Handle.to_string handle; by });
              Lwt_condition.broadcast t.changed (handle, None))
            (saved t book))

let github t handle ~login =
  match Roster.find (roster t) handle with
  | Some (Active member) -> (
      match Member.make { member.profile with github = Some login } ~seat:member.seat ~role:member.role with
      | Ok member -> enrolled t member
      | Error (`Member _) -> Ok ())
  | Some (Departed _) -> Error (`Door (Departed handle))
  | None -> Ok ()

let changed t = Lwt.map ignore (Lwt_condition.wait t.changed)

let ended t handle entry =
  let rec wait () =
    Lwt.bind (Lwt_condition.wait t.changed) (fun (gone, invite) ->
        match (Handle.compare gone handle, invite, entry) with
        | 0, None, _ -> Lwt.return_unit
        | 0, Some id, By_invite mine when id = mine.id -> Lwt.return_unit
        | _ -> wait ())
  in
  match entry with
  | Launch -> fst (Lwt.wait ())
  | By_invite invite -> Lwt.pick [ wait (); Duration.sleep (Duration.between (Unix.gettimeofday ()) invite.expires) ]
  | By_sso _ -> wait ()

let asked t (member : Member.t) goal = append t (Goal_asked { goal; by = Handle.to_string member.profile.handle; name = member.profile.name })
