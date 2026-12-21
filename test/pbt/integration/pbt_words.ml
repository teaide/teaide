open QCheck2

(** What a text a person reads turned out to be. *)
type read = Words | Json of Yojson.Safe.t

let words = Gen.(map (String.concat " ") (list_size (int_range 2 5) (string_size ~gen:(char_range 'a' 'z') (int_range 1 8))))

let error : Integration.Hub.error Gen.t =
  let open Gen in
  let number = int_range 0 599 in
  let config : Integration.Config.error t =
    oneof
      [
        map (fun variables -> Integration.Config.Unset_variables variables) (list_size (int_range 1 3) words);
        map (fun word -> Integration.Config.Unknown_transport word) words;
        map (fun word -> Integration.Config.Unknown_auth word) words;
        pure Integration.Config.No_transport;
        pure Integration.Config.No_list;
        map (fun word -> Integration.Config.Unknown_integration word) words;
        map (fun word -> Integration.Config.Unknown_use word) words;
      ]
  in
  let client : Integration.Client.error t =
    let detail = oneof [ pure `Null; map (fun text -> `String text) words; map (fun code -> `Assoc [ ("code", `String code) ]) words; map (fun json -> `Assoc [ ("error", json) ]) Pbt.json ] in
    oneof
      [
        map (fun program -> Integration.Client.Missing_program program) words;
        pure Integration.Client.Closed;
        pure Integration.Client.Silent;
        map2 (fun metadata scope -> Integration.Client.Unauthorized { metadata; scope }) (option words) (option words);
        pure Integration.Client.Forbidden;
        map (fun status -> Integration.Client.Status status) number;
        pure Integration.Client.Malformed;
        map2 (fun code message -> Integration.Client.Server { code; message }) number words;
        pure Integration.Client.No_endpoint;
        map2 (fun text error -> Integration.Client.Tool_failed { text; error }) (oneof [ words; pure "" ]) detail;
        map2 (fun code said -> Integration.Client.Exited { code; said }) number (oneof [ words; pure "" ]);
      ]
  in
  let oauth : Integration.Oauth.error t =
    oneof
      [
        map (fun issuer -> Integration.Oauth.No_server issuer) words;
        map (fun issuer -> Integration.Oauth.No_pkce issuer) words;
        map (fun issuer -> Integration.Oauth.No_client issuer) words;
        map3 (fun endpoint status code -> Integration.Oauth.Refused { endpoint; status; code }) words number (option words);
        map (fun url -> Integration.Oauth.Malformed url) words;
        map (fun code -> Integration.Oauth.Denied code) words;
        map (fun issuer -> Integration.Oauth.Wrong_issuer issuer) words;
      ]
  in
  let keychain : Integration.Keychain.error t =
    oneof
      [
        map (fun reason -> Integration.Keychain.Unavailable reason) words;
        map (fun place -> Integration.Keychain.Missing place) words;
        pure Integration.Keychain.Turned_off;
        map (fun code -> Integration.Keychain.Refused code) number;
        map (fun account -> Integration.Keychain.Unsafe_account account) words;
      ]
  in
  let vault : Integration.Vault.error t =
    oneof
      [
        map2 (fun path report -> Integration.Vault.Unreadable { path; report }) words words;
        map2 (fun path report -> Integration.Vault.Unwritable { path; report }) words words;
      ]
  in
  let openapi : Integration.Openapi.error t =
    oneof
      [
        map (fun path -> Integration.Openapi.Unreadable path) words;
        map2 (fun url status -> Integration.Openapi.Not_fetched { url; status }) words number;
        map (fun version -> Integration.Openapi.Unsupported version) words;
        map (fun reason -> Integration.Openapi.Rejected reason) words;
      ]
  in
  let yaml : Integration.Yaml.error t =
    oneof
      [
        map (fun line -> Integration.Yaml.Unclosed line) number;
        map (fun line -> Integration.Yaml.Unexpected line) number;
        map (fun alias -> Integration.Yaml.Unknown_alias alias) words;
      ]
  in
  let hub : Integration.Hub.problem t =
    oneof
      [
        map (fun name -> Integration.Hub.Unknown_integration name) words;
        map (fun name -> Integration.Hub.Unavailable name) words;
        map2 (fun integration url -> Integration.Hub.Needs_login { integration; url }) words words;
        map2 (fun integration variables -> Integration.Hub.Needs_secrets { integration; variables }) words (list_size (int_range 1 3) words);
        map (fun name -> Integration.Hub.Not_waiting name) words;
        map (fun call -> Integration.Hub.Unknown_call call) words;
        map (fun reason -> Integration.Hub.Bad_argument reason) words;
        map (fun reason -> Integration.Hub.Not_built reason) words;
        pure Integration.Hub.Not_listening;
        map (fun code -> Integration.Hub.Not_opened code) number;
        map (fun reason -> Integration.Hub.Unwritable reason) words;
        map (fun reason -> Integration.Hub.Crashed reason) words;
        map2 (fun integration variable -> Integration.Hub.Not_needed { integration; variable }) words words;
      ]
  in
  oneof
    [
      map (fun error -> `Config error) config;
      map (fun error -> `Client error) client;
      map (fun reason -> `Http (Integration.Http.Unreachable reason)) words;
      map (fun error -> `Oauth error) oauth;
      map (fun error -> `Keychain error) keychain;
      map (fun error -> `Vault error) vault;
      map (fun error -> `Openapi error) openapi;
      map (fun error -> `Yaml error) yaml;
      map (fun problem -> `Hub problem) hub;
    ]

let spoken text =
  let read = match Yojson.Safe.from_string text with json -> Json json | exception Yojson.Json_error _ -> Words in
  match (Derived.Words.of_string text, read) with Some _, Words -> true | None, _ | _, Json _ -> false

let () =
  let count = Pbt.count 500 in
  Pbt.run
    [
      Test.make ~name:"every way an integration fails is said in words, never as JSON" ~count ~print:Integration.Hub.said error (fun error ->
          spoken (Integration.Hub.said error));
      Test.make ~name:"every problem a failed integration call becomes holds words, never JSON" ~count
        Gen.(pair error (pair words words))
        ~print:(fun (error, _) -> Integration.Hub.said error)
        (fun (error, (integration, tool)) ->
          let rec texts (json : Yojson.Safe.t) =
            match json with
            | `String text -> [ text ]
            | `List items -> List.concat_map texts items
            | `Assoc fields -> List.concat_map (fun (_, value) -> texts value) fields
            | `Null | `Bool _ | `Int _ | `Intlit _ | `Float _ -> []
          in
          List.for_all spoken (texts (Protocol.problem_to_json (Integration.Hub.problem ~integration ~tool error) :> Yojson.Safe.t)));
      Test.make ~name:"every way a project's toolchain fails is said in words, never as JSON" ~count ~print:Toolchain.said
        (let open Gen in
         oneof
           [
             map2 (fun path report -> Toolchain.Unreadable_config { path; report }) words words;
             map2 (fun path reason -> Toolchain.Malformed_config { path; reason }) words words;
             pure Toolchain.Opam_missing;
             map3 (fun switch status output -> Toolchain.Opam_refused { switch; status; output }) words (int_range 0 255) (oneof [ words; pure "" ]);
             map (fun part -> Toolchain.Environment_malformed part) words;
           ])
        (fun error -> spoken (Toolchain.said error));
    ]
