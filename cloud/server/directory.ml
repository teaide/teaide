open Jsonkit.Primitives
open Derived.Lenient

type proven = { domain : Cloud_wire.Domain.t; provider : Cloud_wire.Provider.t; tenant : string option }
type records = { texts : string list; servers : string list; tenant : string option }
type record = { data : string option [@option] } [@@deriving of_json]
type answer = { answers : record list option [@key "Answer"] [@option] } [@@deriving of_json]

let proven domain ~record { texts; servers; tenant } =
  let at_google = List.exists (fun server -> List.exists (fun suffix -> String.ends_with ~suffix server) [ ".google.com."; ".googlemail.com." ]) servers in
  Option.map
    (fun _ ->
      { domain; provider = (match (at_google, tenant) with true, _ | false, None -> Cloud_wire.Provider.Google | false, Some _ -> Microsoft); tenant })
    (List.find_opt (String.equal record) texts)

let look (config : Config.t) domain =
  let open Lwt_result.Syntax in
  let named = Cloud_wire.Domain.to_string domain in
  let asked kind =
    Lwt.map
      (function
        | Ok ({ status = Named Success; body; _ } : Openid.Fetch.response) ->
            Result.fold (Derived.parsed answer_of_json body)
              ~ok:(fun { answers } -> Ok (List.filter_map (fun { data } -> data) (Option.value ~default:[] answers)))
              ~error:(fun _ -> Error (`Directory "the resolver's answer does not read"))
        | Ok { status; _ } -> Error (`Directory (Printf.sprintf "the resolver answered with status %d" (Status.code status)))
        | Error (`Fetch report) -> Error (`Directory report))
      (Openid.Fetch.fetch (Get { url = config.dns ^ "?" ^ Openid.Fetch.form [ ("name", named); ("type", kind) ]; headers = [ "Accept: application/dns-json" ] }))
  in
  let unquoted text = match String.split_on_char '"' text with [ bare ] -> bare | parts -> String.concat "" (List.filteri (fun at _ -> at land 1 = 1) parts) in
  let server data = Option.map (fun at -> String.lowercase_ascii (String.sub data (at + 1) (String.length data - at - 1))) (String.rindex_opt data ' ') in
  let tenant () =
    match Config.provider config Microsoft with
    | Some (Microsoft { issuer = Per_tenant { before; after }; _ }) ->
        Lwt.map
          (fun fetched ->
            Option.bind
              (match fetched with
              | Ok ({ status = Named Success; body; _ } : Openid.Fetch.response) -> Openid.Discovery.of_body body
              | Ok _ | Error (`Fetch _) -> None)
              (fun (found : Openid.Discovery.t) ->
                match String.starts_with ~prefix:before found.issuer && String.ends_with ~suffix:after found.issuer with
                | true -> Some (String.sub found.issuer (String.length before) (String.length found.issuer - String.length before - String.length after))
                | false -> None))
          (Openid.Fetch.fetch (Get { url = Openid.Discovery.url ~issuer:(before ^ named ^ after); headers = [ "Accept: application/json" ] }))
    | Some (Microsoft _ | Github _ | Google _ | Apple _) | None -> Lwt.return_none
  in
  let* texts = asked "TXT" in
  let* servers = asked "MX" in
  let* tenant = Lwt.map Result.ok (tenant ()) in
  Lwt.return_ok { texts = List.map unquoted texts; servers = List.filter_map server servers; tenant }
