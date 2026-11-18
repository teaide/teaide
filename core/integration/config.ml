type transport =
  | Stdio of { command : string; args : string list; env : (string * string) list }
  | Http of { url : string; token : string option }

type use = Demo of transport | Live of transport | Off of string

type live = { needs : string list; reach : string; docs : string }

type t = { name : string; title : string; category : string; use : use; live : live }

let parse json =
  let open Yojson.Safe.Util in
  let text key json = Option.value ~default:"" (to_string_option (member key json)) in
  let expanded value =
    let rec go acc rest =
      match String.index_opt rest '$' with
      | Some i when i + 1 < String.length rest && rest.[i + 1] = '{' -> (
          match String.index_from_opt rest i '}' with
          | None -> Ok (acc ^ rest)
          | Some j -> (
              let variable = String.sub rest (i + 2) (j - i - 2) in
              match Sys.getenv_opt variable with
              | None | Some "" -> Error variable
              | Some found -> go (acc ^ String.sub rest 0 i ^ found) (String.sub rest (j + 1) (String.length rest - j - 1))))
      | _ -> Ok (acc ^ rest)
    in
    go "" value
  in
  let transport json =
    let strings key = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member key json))) in
    let env =
      List.fold_right
        (fun (key, value) acc ->
          Result.bind acc (fun acc -> Result.map (fun value -> (key, value) :: acc) (expanded (Option.value ~default:"" (to_string_option value)))))
        (Option.value ~default:[] (to_option to_assoc (member "env" json)))
        (Ok [])
    in
    let token () =
      Option.fold ~none:(Ok None) ~some:(fun token -> Result.map Option.some (expanded token)) (to_string_option (member "token" json))
    in
    let missing variable = Error ("нет переменной окружения " ^ variable) in
    match text "transport" json with
    | "" | "stdio" -> (
        match env with
        | Error variable -> missing variable
        | Ok env -> Ok (Stdio { command = text "command" json; args = strings "args"; env }))
    | "http" -> Result.fold ~error:missing ~ok:(fun token -> Ok (Http { url = text "url" json; token })) (token ())
    | other -> Error ("транспорт " ^ other ^ " пока не подключён")
  in
  let entry json =
    let name = text "name" json in
    let chosen key wrap = Result.fold ~ok:wrap ~error:(fun reason -> Off reason) (transport (member key json)) in
    let use =
      match text "use" json with
      | "demo" -> chosen "demo" (fun transport -> Demo transport)
      | "live" -> chosen "live" (fun transport -> Live transport)
      | _ -> Off "выключена"
    in
    let live = member "live" json in
    let reach =
      match text "transport" live with
      | "http" | "sse" -> text "url" live ^ (match text "auth" live with "" | "none" -> "" | auth -> ", " ^ auth)
      | "openapi" -> "OpenAPI " ^ text "spec" live
      | "stdio" -> String.concat " " (text "command" live :: List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "args" live))))
      | _ -> ""
    in
    {
      name;
      title = Option.value ~default:name (to_string_option (member "title" json));
      category = text "category" json;
      use;
      live =
        {
          needs = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "needs" json)));
          reach;
          docs = text "docs" json;
        };
    }
  in
  match member "integrations" json with
  | `List entries -> Ok (List.map entry (List.filter (fun json -> text "name" json <> "") entries))
  | _ | (exception Type_error _) -> Error (`Config "нет списка integrations")
