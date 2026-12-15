open Jsonkit.Primitives

(** Whether a tool only reads. *)
type access = Reads [@name "reads"] | Changes [@name "changes"] [@@deriving to_json] [@@compact_variants]

(** A tool as the probe lists it. *)
type tool = { name : string; access : access } [@@deriving to_json]

let () =
  let shown json = print_endline (Yojson.Safe.pretty_to_string json) in
  let failed (error : Integration.Hub.error) =
    prerr_endline (Yojson.Basic.to_string (Integration.Hub.error_to_json error));
    exit 1
  in
  let tools (tools : Integration.Client.tool list) =
    (list_to_json tool_to_json (List.map (fun (tool : Integration.Client.tool) -> { name = tool.name; access = (match tool.access with Reads -> Reads | Changes -> Changes) }) tools)
      : Yojson.Basic.t
      :> Yojson.Safe.t)
  in
  let rec value (json : Yojson.Safe.t) : Value.t =
    match json with
    | `String text -> V_string text
    | `Int number -> V_number (Float.of_int number)
    | `Float number -> V_number number
    | `Bool truth -> V_bool truth
    | `List items -> V_list (List.map value items)
    | other -> (
        match Derived.Object.fields other with
        | Some fields -> V_record (List.sort compare (List.map (fun (key, field) -> (key, value field)) fields))
        | None -> V_unit)
  in
  match Array.to_list Sys.argv with
  | [ _; "yaml"; file ] -> (
      match Integration.Yaml.parse (In_channel.with_open_bin file In_channel.input_all) with
      | Ok json -> print_string (Yojson.Safe.to_string json)
      | Error error -> failed (error :> Integration.Hub.error))
  | _ :: ("mcp" | "sse") :: url :: rest ->
      let endpoint =
        match Sys.argv.(1) with
        | "sse" -> Integration.Client.Events { url; bearer = None }
        | _ -> Integration.Client.Streamable { url; bearer = None }
      in
      Lwt_main.run
        (Lwt.bind (Integration.Client.connect endpoint) (function
          | Error error -> Lwt.return (failed (error :> Integration.Hub.error))
          | Ok (client, listed) -> (
              shown (tools listed);
              match rest with
              | [ tool; arguments ] ->
                  Lwt.map
                    (function Ok json -> shown json | Error error -> failed (error :> Integration.Hub.error))
                    (Integration.Client.call client tool (Yojson.Safe.from_string arguments))
              | _ -> Lwt.return_unit)))
  | [ _; "oauth"; url ] ->
      Lwt_main.run
        (Lwt.bind (Integration.Client.connect (Integration.Client.Streamable { url; bearer = None })) (function
          | Ok _ -> Lwt.return (print_endline "the server let us in without a login")
          | Error (`Client (Integration.Client.Unauthorized challenge)) ->
              shown (Integration.Oauth.challenge_to_json challenge :> Yojson.Safe.t);
              Lwt.bind (Integration.Oauth.discover ~resource:url challenge) (function
                | Error error -> Lwt.return (failed (error :> Integration.Hub.error))
                | Ok discovery ->
                    shown (Integration.Oauth.json_of_discovery discovery);
                    Lwt.map
                      (function
                        | Ok flow -> print_endline (Integration.Oauth.url flow)
                        | Error error -> failed (error :> Integration.Hub.error))
                      (Integration.Oauth.authorize discovery Integration.Oauth.Registered
                         ~redirect:"http://127.0.0.1:52817/oauth/callback"))
          | Error error -> Lwt.return (failed (error :> Integration.Hub.error))))
  | _ :: "openapi" :: spec :: name :: rest ->
      Lwt_main.run
        (Lwt.bind (Integration.Openapi.load ~name ~spec ~base:None ~token:None) (function
          | Error error -> Lwt.return (failed (error :> Integration.Hub.error))
          | Ok api -> (
              Printf.printf "%d operations, base %s\n%!"
                (List.length (Api.operations (Integration.Openapi.api api)))
                (Api.base (Integration.Openapi.api api));
              match rest with
              | [ key; required ] -> (
                  let name = "api." ^ name ^ "." ^ key in
                  match
                    Integration.Openapi.answer api ~name
                      (V_record [ ("options", V_record []); ("required", value (Yojson.Safe.from_string required)) ])
                  with
                  | None -> Lwt.return (prerr_endline ("no operation " ^ key))
                  | Some answered ->
                      Lwt.map
                        (fun result ->
                          print_endline
                            (match result with Ok value -> "Ok " ^ Value.to_elm value | Error value -> "Error " ^ Value.to_elm value))
                        answered)
              | [ "source" ] -> Lwt.return (print_string (Device.source (Integration.Openapi.device api)))
              | _ -> Lwt.return_unit)))
  | _ ->
      prerr_endline "usage: probe yaml FILE | probe mcp URL [TOOL JSON] | probe sse URL | probe oauth URL | probe openapi SPEC NAME [KEY JSON | source]";
      exit 2
