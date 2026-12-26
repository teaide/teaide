open Jsonkit.Primitives

type credential = Anonymous | Bearer of string | Unset of string | Kept of string | Oauth of Oauth.client
type token = { variable : string; value : string }
type piece = Text of string | Secret of string

type transport =
  | Stdio of { command : string; args : string list; env : (string * piece list) list }
  | Http of { url : string; credential : credential }
  | Sse of { url : string; credential : credential }
  | Openapi of { spec : string; base : string option; token : token option }

type error =
  | Unset_variables of string list [@name "unset_variables"]
  | Unknown_transport of string [@name "unknown_transport"]
  | Unknown_auth of string [@name "unknown_auth"]
  | No_transport [@name "no_transport"]
  | No_list [@name "no_list"]
  | Unknown_integration of string [@name "unknown_integration"]
  | Unknown_use of string [@name "unknown_use"]
[@@deriving to_json] [@@compact_variants]

type use = Demo of (transport, [ `Config of error ]) result | Live of (transport, [ `Config of error ]) result | Off | Held
type live = { needs : string list; reach : string; docs : string }

type t = {
  name : string;
  title : string;
  category : string;
  use : use;
  sides : [ `Demo | `Live ] list;
  live : live;
}

(** The file as a person writes it, read for what fits. *)
module File = struct
  open Derived.Lenient

  (** How an integration is reached, in demo or live. *)
  type transport = {
    transport : string option; [@option]
    auth : string option; [@option]
    token : string option; [@option]
    client_id : string option; [@option]
    client_secret : string option; [@option]
    url : string option; [@option]
    command : string option; [@option]
    args : string list option; [@option]
    env : Derived.Foreign.t Derived.Keyed.t option; [@option]
    spec : string option; [@option]
    base : string option; [@option]
    name : string option; [@option]
  }
  [@@deriving of_json]

  type entry = {
    name : string option; [@option]
    title : string option; [@option]
    category : string option; [@option]
    use : string option; [@option]
    needs : string list option; [@option]
    docs : string option; [@option]
    demo : transport option; [@option]
    live : transport option; [@option]
  }
  [@@deriving of_json]

  type t = { integrations : Derived.Foreign.t list option [@option] } [@@deriving json]
end

(** How the file names an integration's transport; none named is stdio. *)
module Way = struct
  type t = Stdio [@name "stdio"] | Http [@name "http"] | Sse [@name "sse"] | Openapi [@name "openapi"] [@@deriving json] [@@compact_variants]
end

(** How the file names a transport's proof of who calls. *)
module Auth = struct
  type t = Nothing [@name "none"] | Bearer [@name "bearer"] | Oauth [@name "oauth"] | Header [@name "header"] [@@deriving json] [@@compact_variants]
end

(** Which side of an integration the file turns on. *)
module Use = struct
  type t = Demo [@name "demo"] | Live [@name "live"] | Off [@name "off"] [@@deriving json] [@@compact_variants]
end

(** How an integration is used, as the file says it. *)
type used = { use : Use.t } [@@deriving to_json]

let word of_json given =
  Option.fold ~none:(Ok None)
    ~some:(fun word -> Option.fold ~none:(Error word) ~some:(fun read -> Ok (Some read)) (Derived.Word.read of_json word))
    (Derived.Words.spoken given)

let parse ~lookup json =
  let text = Option.value ~default:"" in
  let strings = Option.value ~default:[] in
  let expanded value =
    let n = String.length value and buffer = Buffer.create (String.length value) in
    let rec go i missing =
      if i >= n then missing
      else if value.[i] = '$' && i + 1 < n && value.[i + 1] = '{' then
        match String.index_from_opt value i '}' with
        | None ->
            Buffer.add_string buffer (String.sub value i (n - i));
            missing
        | Some j ->
            let variable = String.sub value (i + 2) (j - i - 2) in
            go (j + 1)
              (Option.fold ~none:(variable :: missing)
                 ~some:(fun found ->
                   Buffer.add_string buffer found;
                   missing)
                 (lookup variable))
      else begin
        Buffer.add_char buffer value.[i];
        go (i + 1) missing
      end
    in
    match go 0 [] with [] -> Ok (Buffer.contents buffer) | missing -> Error (List.rev missing)
  in
  let gathered results =
    List.fold_right
      (fun result acc ->
        match (result, acc) with
        | Ok value, Ok values -> Ok (value :: values)
        | Error missing, Ok _ | Ok _, Error missing -> Error missing
        | Error missing, Error more -> Error (missing @ more))
      results (Ok [])
  in
  let unset names = Error (`Config (Unset_variables (List.sort_uniq compare names))) in
  let transport side needs (given : File.transport option) =
    let credential (json : File.transport) =
      match word Auth.of_json json.auth with
      | Ok (None | Some Nothing) -> Ok Anonymous
      | Ok (Some Bearer) -> (
          match json.token with
          | Some token -> (
              match expanded token with
              | Ok value -> Ok (Bearer value)
              | Error [ variable ] -> Ok (Unset variable)
              | Error names -> Error (`Unset names))
          | None -> Ok Anonymous)
      | Ok (Some Oauth) -> (
          let named suffix given =
            Option.fold
              ~none:
                (List.find_map
                   (fun need -> if String.ends_with ~suffix:("_CLIENT_" ^ String.uppercase_ascii suffix) need then Some ("${" ^ need ^ "}") else None)
                   needs)
              ~some:Option.some given
          in
          match named "id" json.client_id with
          | None -> Ok (Oauth Oauth.Registered)
          | Some id -> (
              match (expanded id, Option.map expanded (named "secret" json.client_secret)) with
              | Ok id, None -> Ok (Oauth (Oauth.Configured { id; secret = None }))
              | Ok id, Some (Ok secret) -> Ok (Oauth (Oauth.Configured { id; secret = Some secret }))
              | Error missing, Some (Error more) -> Error (`Unset (missing @ more))
              | Error missing, (None | Some (Ok _)) | Ok _, Some (Error missing) -> Error (`Unset missing)))
      | Ok (Some Header) -> Error (`Auth (Derived.Word.said Auth.to_json Header))
      | Error other -> Error (`Auth other)
    in
    let remote (json : File.transport) wrap =
      match (expanded (text json.url), credential json) with
      | Ok url, Ok credential -> Ok (wrap url credential)
      | _, Error (`Auth other) -> Error (`Config (Unknown_auth other))
      | Error missing, Ok _ | Ok _, Error (`Unset missing) -> unset missing
      | Error missing, Error (`Unset more) -> unset (missing @ more)
    in
    match given with
    | Some json -> (
        match word Way.of_json json.transport with
        | Ok (None | Some Stdio) -> (
            let secrets = match side with `Live -> needs | `Demo -> [] in
            let pieces value =
              let n = String.length value in
              let rec go i found =
                match String.index_from_opt value i '$' with
                | _ when i >= n -> Ok (List.rev found)
                | None -> Ok (List.rev (Text (String.sub value i (n - i)) :: found))
                | Some at -> (
                    let found = if at > i then Text (String.sub value i (at - i)) :: found else found in
                    match (at + 1 < n && value.[at + 1] = '{', String.index_from_opt value at '}') with
                    | true, Some close ->
                        let variable = String.sub value (at + 2) (close - at - 2) in
                        Result.bind
                          (if List.mem variable secrets then Ok (Secret variable)
                           else Result.map (fun text -> Text text) (expanded ("${" ^ variable ^ "}")))
                          (fun piece -> go (close + 1) (piece :: found))
                    | (true | false), _ -> go (at + 1) (Text "$" :: found))
              in
              go 0 []
            in
            let given =
              Option.fold ~none:[]
                ~some:(fun (Derived.Keyed.Keyed pairs) ->
                  List.map
                    (fun (key, value) -> Result.map (fun value -> (key, value)) (pieces (Result.value ~default:"" (Derived.Foreign.read string_of_json value))))
                    pairs)
                json.env
            in
            let env =
              Result.map
                (fun given ->
                  let named = List.concat_map (fun (_, pieces) -> List.filter_map (function Secret name -> Some name | Text _ -> None) pieces) given in
                  given @ List.filter_map (fun need -> if List.mem need named || List.mem_assoc need given then None else Some (need, [ Secret need ])) secrets)
                (gathered given)
            in
            match (gathered (List.map expanded (text json.command :: strings json.args)), env) with
            | Ok (command :: args), Ok env -> Ok (Stdio { command; args; env })
            | Ok [], _ -> Error (`Config No_transport)
            | Error missing, Ok _ | Ok _, Error missing -> unset missing
            | Error missing, Error more -> unset (missing @ more))
        | Ok (Some Http) -> remote json (fun url credential -> Http { url; credential })
        | Ok (Some Sse) -> remote json (fun url credential -> Sse { url; credential })
        | Ok (Some Openapi) -> (
            let variable token =
              let n = String.length token in
              if n > 3 && String.starts_with ~prefix:"${" token && String.index_opt token '}' = Some (n - 1) then String.sub token 2 (n - 3)
              else "TEAIDE_" ^ String.uppercase_ascii (String.map (fun c -> if c = '-' then '_' else c) (text json.name)) ^ "_TOKEN"
            in
            let token =
              match (word Auth.of_json json.auth, json.token) with
              | Ok (Some (Bearer | Header)), Some token -> Result.map (fun value -> Some { variable = variable token; value }) (expanded token)
              | (Ok (None | Some (Nothing | Bearer | Oauth | Header)) | Error _), _ -> Ok None
            in
            let base = Option.fold ~none:(Ok None) ~some:(fun base -> Result.map Option.some (expanded base)) json.base in
            match (expanded (text json.spec), base, token) with
            | Ok spec, Ok base, Ok token -> Ok (Openapi { spec; base; token })
            | spec, base, token ->
                unset
                  (List.concat_map
                     (function Error missing -> missing | Ok () -> [])
                     [ Result.map ignore spec; Result.map ignore base; Result.map ignore token ]))
        | Error other -> Error (`Config (Unknown_transport other)))
    | None -> Error (`Config No_transport)
  in
  let entry (json : File.entry) =
    let name = text json.name and needs = strings json.needs in
    let live field = Option.bind json.live field in
    {
      name;
      title = Option.value ~default:name json.title;
      category = text json.category;
      use =
        (match word Use.of_json json.use with
        | Ok (Some Demo) -> Demo (transport `Demo needs json.demo)
        | Ok (Some Live) -> Live (transport `Live needs json.live)
        | Ok (None | Some Off) | Error _ -> Off);
      sides = List.filter_map (fun (given, side) -> Option.map (fun _ -> side) given) [ (json.demo, `Demo); (json.live, `Live) ];
      live =
        {
          needs;
          reach =
            (match Option.map (Derived.Word.read Way.of_json) (live (fun live -> live.transport)) with
            | Some (Some (Http | Sse)) ->
                text (live (fun live -> live.url))
                ^ Option.fold ~none:""
                    ~some:(fun auth -> match Derived.Word.read Auth.of_json auth with Some Nothing -> "" | Some (Bearer | Oauth | Header) | None -> ", " ^ auth)
                    (Derived.Words.spoken (live (fun live -> live.auth)))
            | Some (Some Openapi) -> "OpenAPI " ^ text (live (fun live -> live.spec))
            | Some (Some Stdio) -> String.concat " " (text (live (fun live -> live.command)) :: strings (live (fun live -> live.args)))
            | Some None | None -> "");
          docs = text json.docs;
        };
    }
  in
  match Derived.read File.of_json json with
  | Ok { integrations = Some entries } ->
      Ok
        (List.map entry
           (List.filter (fun (json : File.entry) -> text json.name <> "") (List.filter_map (fun entry -> Result.to_option (Derived.Foreign.read File.entry_of_json entry)) entries)))
  | Ok { integrations = None } | Error _ -> Error (`Config No_list)

let choice word =
  Option.fold ~none:(Error (`Config (Unknown_use word)))
    ~some:(function Use.Demo -> Ok `Demo | Live -> Ok `Live | Off -> Ok `Off)
    (Derived.Word.read Use.of_json word)

let chosen ~name choice json =
  let read entry = Result.to_option (Derived.Foreign.read File.entry_of_json entry) in
  let named entry = Option.bind (read entry) (fun (entry : File.entry) -> entry.name) = Some name in
  match Derived.read File.of_json json with
  | Ok { integrations = Some entries } -> (
      match List.find_opt named entries with
      | None -> Error (`Config (Unknown_integration name))
      | Some entry -> (
          let use = match choice with `Demo -> Use.Demo | `Live -> Live | `Off -> Off in
          let used entry = Derived.Foreign.taken (Derived.merged ~own:[ "use" ] (used_to_json { use }) (Derived.Foreign.given entry)) in
          match (choice, read entry) with
          | `Off, _ | `Demo, Some { demo = Some _; _ } | `Live, Some { live = Some _; _ } ->
              Ok
                (Derived.merged ~own:[ "integrations" ]
                   (File.to_json { integrations = Some (List.map (fun entry -> match named entry with true -> used entry | false -> entry) entries) })
                   json)
          | (`Demo | `Live), _ -> Error (`Config No_transport)))
  | Ok { integrations = None } | Error _ -> Error (`Config No_list)
