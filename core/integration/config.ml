type credential = Anonymous | Bearer of string | Unset of string | Oauth of Oauth.client
type token = { variable : string; value : string }
type piece = Text of string | Secret of string

type transport =
  | Stdio of { command : string; args : string list; env : (string * piece list) list }
  | Http of { url : string; credential : credential }
  | Sse of { url : string; credential : credential }
  | Openapi of { spec : string; base : string option; token : token option }

type error =
  | Unset_variables of string list
  | Unknown_transport of string
  | Unknown_auth of string
  | No_transport
  | No_list
  | Unknown_integration of string
  | Unknown_use of string

type use = Demo of (transport, [ `Config of error ]) result | Live of (transport, [ `Config of error ]) result | Off
type live = { needs : string list; reach : string; docs : string }

type t = {
  name : string;
  title : string;
  category : string;
  use : use;
  sides : [ `Demo | `Live ] list;
  live : live;
}

let json_of_error error =
  let tagged tag fields = `Assoc (("error", `String tag) :: fields) in
  match error with
  | Unset_variables names -> tagged "unset_variables" [ ("variables", `List (List.map (fun name -> `String name) names)) ]
  | Unknown_transport kind -> tagged "unknown_transport" [ ("transport", `String kind) ]
  | Unknown_auth kind -> tagged "unknown_auth" [ ("auth", `String kind) ]
  | No_transport -> tagged "no_transport" []
  | No_list -> tagged "no_list" []
  | Unknown_integration name -> tagged "unknown_integration" [ ("name", `String name) ]
  | Unknown_use word -> tagged "unknown_use" [ ("use", `String word) ]

let member key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let text key json = match member key json with `String text -> text | _ -> ""

let parse ~lookup json =
  let strings key json =
    match member key json with `List items -> List.filter_map (function `String text -> Some text | _ -> None) items | _ -> []
  in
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
  let transport side needs json =
    let credential () =
      match text "auth" json with
      | "" | "none" -> Ok Anonymous
      | "bearer" -> (
          match member "token" json with
          | `String token -> (
              match expanded token with
              | Ok value -> Ok (Bearer value)
              | Error [ variable ] -> Ok (Unset variable)
              | Error names -> Error (`Unset names))
          | _ -> Ok Anonymous)
      | "oauth" -> (
          let named suffix =
            match member ("client_" ^ suffix) json with
            | `String given -> Some given
            | _ ->
                List.find_map
                  (fun need ->
                    if String.ends_with ~suffix:("_CLIENT_" ^ String.uppercase_ascii suffix) need then Some ("${" ^ need ^ "}") else None)
                  needs
          in
          match named "id" with
          | None -> Ok (Oauth Oauth.Registered)
          | Some id -> (
              match (expanded id, Option.map expanded (named "secret")) with
              | Ok id, None -> Ok (Oauth (Oauth.Configured { id; secret = None }))
              | Ok id, Some (Ok secret) -> Ok (Oauth (Oauth.Configured { id; secret = Some secret }))
              | Error missing, Some (Error more) -> Error (`Unset (missing @ more))
              | Error missing, (None | Some (Ok _)) | Ok _, Some (Error missing) -> Error (`Unset missing)))
      | other -> Error (`Auth other)
    in
    let remote wrap =
      match (expanded (text "url" json), credential ()) with
      | Ok url, Ok credential -> Ok (wrap url credential)
      | _, Error (`Auth other) -> Error (`Config (Unknown_auth other))
      | Error missing, Ok _ | Ok _, Error (`Unset missing) -> unset missing
      | Error missing, Error (`Unset more) -> unset (missing @ more)
    in
    match json with
    | `Assoc _ -> (
        match text "transport" json with
        | "" | "stdio" -> (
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
              match member "env" json with
              | `Assoc pairs ->
                  List.map (fun (key, value) -> Result.map (fun value -> (key, value)) (pieces (match value with `String text -> text | _ -> ""))) pairs
              | _ -> []
            in
            let env =
              Result.map
                (fun given ->
                  let named = List.concat_map (fun (_, pieces) -> List.filter_map (function Secret name -> Some name | Text _ -> None) pieces) given in
                  given @ List.filter_map (fun need -> if List.mem need named || List.mem_assoc need given then None else Some (need, [ Secret need ])) secrets)
                (gathered given)
            in
            match (gathered (List.map expanded (text "command" json :: strings "args" json)), env) with
            | Ok (command :: args), Ok env -> Ok (Stdio { command; args; env })
            | Ok [], _ -> Error (`Config No_transport)
            | Error missing, Ok _ | Ok _, Error missing -> unset missing
            | Error missing, Error more -> unset (missing @ more))
        | "http" -> remote (fun url credential -> Http { url; credential })
        | "sse" -> remote (fun url credential -> Sse { url; credential })
        | "openapi" -> (
            let variable token =
              let n = String.length token in
              if n > 3 && String.starts_with ~prefix:"${" token && String.index_opt token '}' = Some (n - 1) then String.sub token 2 (n - 3)
              else "TEAIDE_" ^ String.uppercase_ascii (String.map (fun c -> if c = '-' then '_' else c) (text "name" json)) ^ "_TOKEN"
            in
            let token =
              match (text "auth" json, member "token" json) with
              | ("bearer" | "header"), `String token -> Result.map (fun value -> Some { variable = variable token; value }) (expanded token)
              | _ -> Ok None
            in
            let base = match member "base" json with `String base -> Result.map Option.some (expanded base) | _ -> Ok None in
            match (expanded (text "spec" json), base, token) with
            | Ok spec, Ok base, Ok token -> Ok (Openapi { spec; base; token })
            | spec, base, token ->
                unset
                  (List.concat_map
                     (function Error missing -> missing | Ok () -> [])
                     [ Result.map ignore spec; Result.map ignore base; Result.map ignore token ]))
        | other -> Error (`Config (Unknown_transport other)))
    | _ -> Error (`Config No_transport)
  in
  let entry json =
    let name = text "name" json and needs = strings "needs" json in
    let live = member "live" json in
    {
      name;
      title = (match member "title" json with `String title -> title | _ -> name);
      category = text "category" json;
      use =
        (match text "use" json with
        | "demo" -> Demo (transport `Demo needs (member "demo" json))
        | "live" -> Live (transport `Live needs live)
        | _ -> Off);
      sides =
        List.filter_map
          (fun (key, side) -> match member key json with `Assoc _ -> Some side | _ -> None)
          [ ("demo", `Demo); ("live", `Live) ];
      live =
        {
          needs;
          reach =
            (match text "transport" live with
            | "http" | "sse" -> text "url" live ^ (match text "auth" live with "" | "none" -> "" | auth -> ", " ^ auth)
            | "openapi" -> "OpenAPI " ^ text "spec" live
            | "stdio" -> String.concat " " (text "command" live :: strings "args" live)
            | _ -> "");
          docs = text "docs" json;
        };
    }
  in
  match member "integrations" json with
  | `List entries -> Ok (List.map entry (List.filter (fun json -> text "name" json <> "") entries))
  | _ -> Error (`Config No_list)

let choice = function
  | "demo" -> Ok `Demo
  | "live" -> Ok `Live
  | "off" -> Ok `Off
  | other -> Error (`Config (Unknown_use other))

let chosen ~name choice json =
  let replaced key value = function
    | `Assoc fields when List.mem_assoc key fields ->
        `Assoc (List.map (fun (field, old) -> (field, if field = key then value else old)) fields)
    | `Assoc fields -> `Assoc (fields @ [ (key, value) ])
    | other -> other
  in
  match member "integrations" json with
  | `List entries -> (
      match List.find_opt (fun entry -> text "name" entry = name) entries with
      | None -> Error (`Config (Unknown_integration name))
      | Some entry -> (
          let word = match choice with `Demo -> "demo" | `Live -> "live" | `Off -> "off" in
          match (choice, member word entry) with
          | `Off, _ | (`Demo | `Live), `Assoc _ ->
              Ok
                (replaced "integrations"
                   (`List (List.map (fun entry -> if text "name" entry = name then replaced "use" (`String word) entry else entry) entries))
                   json)
          | (`Demo | `Live), _ -> Error (`Config No_transport)))
  | _ -> Error (`Config No_list)
