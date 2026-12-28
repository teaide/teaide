(* The organization's identity provider ends a person's access in any of the forms providers send: the person is out at
   once, everybody else stays, and the answer says what is true. *)
open QCheck2

(** How a provider says that a person is no longer active, or something else about them. *)
type says =
  | Patch_flag  (** RFC 7644: the path [active] and [false]. *)
  | Patch_word  (** Microsoft Entra: the path [active] and the word [False]. *)
  | Patch_body
  | Patch_body_word
  | Put
  | Delete
  | Patch_name  (** A new name, which ends nothing. *)
  | Still_active
[@@deriving show { with_path = false }, enumerate]

let people = [ "maya-chen"; "sam-okafor"; "lena-fischer" ]

let holds asks =
  let session = Protocol.Session_id "s" in
  let dir = Pbt.temp_dir "teaide-pbt-scim" in
  let org = Filename.concat dir "org" in
  Unix.mkdir org 0o700;
  Out_channel.with_open_bin (Filename.concat org "people.json") (fun channel ->
      Printf.fprintf channel {|{"members":[%s]}|}
        (String.concat "," (List.map (fun handle -> Printf.sprintf {|{"handle":%S,"name":%S,"email":"%s@example.invalid","seat":"full","role":"builder"}|} handle handle handle) people)));
  let log = Result.get_ok (Log.open_ ~dir) in
  let door =
    Team.Door.create log ~session ~project:dir ~org
      ~owner:{ handle = Team.Handle.of_name "Ravi Patel"; name = "Ravi Patel"; email = "ravi@example.invalid"; team = ""; title = ""; layer = None; github = None }
  in
  Result.iter_error (fun _ -> failwith "vault") (Lwt_main.run (Team.Vault.store (Team.Door.vault door) "scim" "bearer"));
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  let team =
    Organization.team log ~session ~project:dir ~config:dir ~door ~veil:(Team.Veil.create ~folder:dir) hub ~pulls:(Inbox.Pulls.create log ~session hub)
      { diff = (fun _ -> Lwt.return_ok ()); layer = (fun _ _ -> Ok ()); access = (fun ~by:_ _ _ ~note:_ -> Ok ()) }
  in
  let asked (who, says) =
    let operation text = "PATCH", Printf.sprintf {|{"schemas":["urn:ietf:params:scim:api:messages:2.0:PatchOp"],"Operations":[%s]}|} text in
    let meth, body =
      match says with
      | Patch_flag -> operation {|{"op":"replace","path":"active","value":false}|}
      | Patch_word -> operation {|{"op":"Replace","path":"active","value":"False"}|}
      | Patch_body -> operation {|{"op":"replace","value":{"active":false}}|}
      | Patch_body_word -> operation {|{"op":"Replace","value":{"active":"False"}}|}
      | Put -> ("PUT", {|{"userName":"x","active":false}|})
      | Delete -> ("DELETE", "")
      | Patch_name -> operation {|{"op":"replace","path":"displayName","value":"False"}|}
      | Still_active -> operation {|{"op":"Replace","path":"active","value":"True"}|}
    in
    match Lwt_main.run (team.web ~origin:"http://localhost" { meth; path = "/scim/v2/Users/" ^ who; query = []; headers = [ ("authorization", "Bearer bearer") ]; body }) with
    | Some page -> page
    | None -> Test.fail_report "no answer"
  in
  let inside who = match Team.Roster.find (Team.Door.roster door) (Result.get_ok (Team.Handle.of_string who)) with Some (Active _) -> true | Some (Departed _) | None -> false in
  let expected =
    List.fold_left
      (fun still ((who, says) as ask) ->
        let page = asked ask in
        let still = match says with Patch_name | Still_active -> still | Patch_flag | Patch_word | Patch_body | Patch_body_word | Put | Delete -> List.filter (fun known -> known <> who) still in
        let says_active = Yojson.Safe.Util.member "active" (try Yojson.Safe.from_string page.body with Yojson.Json_error _ -> `Assoc []) in
        if says_active <> `Null && says_active <> `Bool (List.mem who still) then Test.fail_reportf "the answer about %s is not true: %s" who page.body;
        still)
      people asks
  in
  List.for_all (fun who -> inside who = List.mem who expected || Test.fail_reportf "%s is %s" who (if inside who then "still inside" else "out")) people

let () =
  Unix.putenv "TEAIDE_TEAM_STORE" "file";
  Pbt.run
    [
      Test.make ~name:"a person the identity provider switches off, in any form providers send, is out, and nobody else is" ~count:(Pbt.count 60)
        ~print:Print.(list (pair string show_says))
        Gen.(list_size (int_range 1 5) (pair (oneof_list people) (oneof_list all_of_says)))
        holds;
    ]
