open Lwt.Syntax
open Jsonkit.Primitives

type source = Claude_code | Codex | Anthropic of { key : string }
type heard = { models : Protocol.offered_model list; until : float }

let heard : (source, heard) Hashtbl.t = Hashtbl.create 3
let asking : (source, [ `Changed | `Same ] Lwt.t) Hashtbl.t = Hashtbl.create 3

let known ~anthropic_key =
  let from source = Option.fold ~none:[] ~some:(fun { models; _ } -> models) (Hashtbl.find_opt heard source) in
  match (from Claude_code, from Codex, Option.fold ~none:[] ~some:(fun key -> from (Anthropic { key })) anthropic_key) with
  | [], [], [] -> None
  | claude, codex, anthropic -> Some { Protocol.claude; codex; anthropic }

module Listed = struct
  type row = { id : string; display_name : string option [@option] } [@@deriving of_json]
  type t = { data : row list } [@@deriving of_json]
end

let anthropic key =
  Lwt_preemptive.detach
    (fun () ->
      let curl = Curl.init () and body = Buffer.create 4096 in
      Fun.protect
        ~finally:(fun () -> Curl.cleanup curl)
        (fun () ->
          Curl.set_url curl "https://api.anthropic.com/v1/models?limit=100";
          Curl.set_timeout curl 20;
          Curl.set_httpheader curl [ "anthropic-version: 2023-06-01"; "x-api-key: " ^ key ];
          Curl.set_writefunction curl (fun chunk ->
              Buffer.add_string body chunk;
              String.length chunk);
          Curl.perform curl;
          Result.fold ~error:(fun _ -> [])
            ~ok:(fun ({ data } : Listed.t) ->
              List.map (fun ({ id; display_name } : Listed.row) -> { Runtimes.Offered.model = id; name = Option.value ~default:id display_name; age = Current }) data)
            (Derived.read Listed.of_json (Yojson.Safe.from_string (Buffer.contents body)))))
    ()

let refreshed ~anthropic_key =
  let asked source =
    let cwd = Filename.get_temp_dir_name () in
    match source with
    | Claude_code ->
        let args, environment = Claude.telling ~environment:(Unix.environment ()) in
        Lwt.map (Result.value ~default:[]) (Runtimes.Offered.claude (Runtimes.Wire.spawned ~cwd ~environment ~name:"claude" "claude" args))
    | Codex ->
        let* opened = Runtimes.Codex_server.opened (Runtimes.Wire.spawned ~cwd ~name:"codex" "codex" [ "app-server" ]) in
        Result.fold
          ~error:(fun _ -> Lwt.return [])
          ~ok:(fun server ->
            Lwt.finalize
              (fun () -> Lwt.map (Result.value ~default:[]) (Runtimes.Codex_server.models server))
              (fun () -> Runtimes.Codex_server.closed server))
          opened
    | Anthropic { key } -> anthropic key
  in
  let told source =
    let before = Option.fold ~none:[] ~some:(fun { models; _ } -> models) (Hashtbl.find_opt heard source) in
    let+ listed = Lwt.catch (fun () -> Duration.timeout (Duration.of_seconds 30.) ~late:[] (asked source)) (fun _ -> Lwt.return []) in
    let models, lasting =
      match listed with
      | [] -> (before, Duration.of_seconds 60.)
      | _ :: _ ->
          ( List.map
              (fun ({ model; name; age } : Runtimes.Offered.t) ->
                { Protocol.model; name; age = (match age with Current -> Protocol.Current_model | Older -> Older_model) })
              listed,
            Duration.of_seconds 600. )
    in
    Hashtbl.replace heard source { models; until = Unix.gettimeofday () +. Duration.to_seconds lasting };
    if before = models then `Same else `Changed
  in
  let fresh source =
    match (Hashtbl.find_opt asking source, Hashtbl.find_opt heard source) with
    | Some answer, _ -> answer
    | None, Some { until; _ } when Unix.gettimeofday () < until -> Lwt.return `Same
    | None, (Some _ | None) ->
        let answer = told source in
        Hashtbl.replace asking source answer;
        Lwt.on_termination answer (fun () -> Hashtbl.remove asking source);
        answer
  in
  let+ answers = Lwt_list.map_p fresh (Claude_code :: Codex :: Option.fold ~none:[] ~some:(fun key -> [ Anthropic { key } ]) anthropic_key) in
  if List.mem `Changed answers then `Changed else `Same
