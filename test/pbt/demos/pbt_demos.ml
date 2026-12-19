open QCheck2

let () =
  let count = Pbt.count 200 in
  let word = Gen.oneof [ Pbt.utf8; Gen.oneof_list [ "production"; "preview"; "READY"; "ERROR"; "open"; "OPEN"; "Closed"; "all" ] ] in
  let cased text = Gen.map (fun flips -> String.mapi (fun i c -> if List.nth_opt flips i = Some true then Char.uppercase_ascii c else Char.lowercase_ascii c) text) (Gen.list_size (Gen.return (String.length text)) Gen.bool) in
  let targets : (Demo_ops.Vercel_wire.target * string) list = [ (Production, "production"); (Preview, "preview") ] in
  let states : (Demo_ops.Vercel_wire.state * string) list = [ (Queued, "QUEUED"); (Building, "BUILDING"); (Ready, "READY"); (Error, "ERROR"); (Canceled, "CANCELED") ] in
  let world = Taxonomy.world in
  Pbt.run
    [
      Test.make ~name:"a GitHub resource is read as the same text from a name or a number, and nothing else" ~count
        Gen.(oneof [ map (fun name -> (`String name, Some name)) Pbt.utf8; map (fun n -> (`Int n, Some (string_of_int n))) int; map (fun b -> (`Bool b, None)) bool ])
        (fun (json, expected) ->
          match (Demo_github.Resource.of_json json, expected) with
          | Resource read, Some expected -> read = expected || Test.fail_reportf "%s read as %s" expected read
          | Resource read, None -> Test.fail_reportf "a %s was taken as %s" (Yojson.Basic.to_string json) read
          | exception Jsonkit.Of_json_error _ -> Option.is_none expected);
      Test.make ~name:"a GitHub choice is read from its text or from an object with its name, and nothing else" ~count
        Gen.(oneof [ map (fun name -> (`String name, Some name)) Pbt.utf8; map (fun name -> (`Assoc [ ("name", `String name) ], Some name)) Pbt.utf8; map (fun n -> (`Int n, None)) int ])
        (fun (json, expected) ->
          match (Demo_github.Chosen.of_json json, expected) with
          | Chosen read, Some expected -> read = expected
          | Chosen _, None -> false
          | exception Jsonkit.Of_json_error _ -> Option.is_none expected);
      Test.make ~name:"an issue filter is read in any case as open, closed or all, and any other word is refused" ~count
        Gen.(
          oneof_list [ ("open", Some Demo_github.Only_open); ("closed", Some Only_closed); ("all", Some Every_issue); ("opened", None); ("", None) ] >>= fun (text, expected) ->
          map (fun read -> (read, expected)) (cased text))
        (fun (read, expected) ->
          match (Demo_github.issue_filter_of_json (`String read), expected) with
          | filter, Some expected -> filter = expected
          | _, None -> false
          | exception Jsonkit.Of_json_error _ -> Option.is_none expected);
      Test.make ~name:"Vercel targets keep the known names of a list in order, take one name alone, and refuse any other word alone" ~count
        Gen.(list_size (int_bound 6) word)
        (fun words ->
          let known = List.filter_map (fun word -> List.find_map (fun (target, name) -> if name = word then Some target else None) targets) words in
          let (Demo_ops.Vercel_wire.Targets.Targets listed) = Demo_ops.Vercel_wire.Targets.of_json (`List (List.map (fun word -> `String word) words)) in
          listed = known
          &&
          match words with
          | [ word ] -> (
              match Demo_ops.Vercel_wire.Targets.of_json (`String word) with
              | Targets alone -> alone = known
              | exception Jsonkit.Of_json_error _ -> known = [])
          | _ -> true);
      Test.make ~name:"the states list_deployments keeps are the known words of its comma-separated text, in order" ~count
        Gen.(list_size (int_bound 6) word)
        (fun words ->
          let known = List.filter_map (fun word -> List.find_map (fun (state, name) -> if name = word then Some state else None) states) words in
          let (Demo_ops.Vercel_wire.States.States read) = Demo_ops.Vercel_wire.States.of_json (`String (String.concat "," words)) in
          words = [] || read = known);
      Test.make ~name:"a cell of the demo database goes out as the JSON it stood for before: text, number, truth, null or the document itself" ~count
        Gen.(oneof [ map (fun s -> (World.Postgres.Text s, `String s)) Pbt.utf8; map (fun n -> (World.Postgres.Whole n, `Int n)) int; map (fun b -> (World.Postgres.Truth b, `Bool b)) bool; return (World.Postgres.Nothing, `Null); map (fun json -> (World.Postgres.Document (Yojson.Safe.to_basic json), Yojson.Safe.to_basic json)) Pbt.json ])
        (fun (cell, json) -> Yojson.Basic.equal (Demo_ops.Pg_wire.cell_to_json cell) json || Test.fail_reportf "%s" (Yojson.Basic.to_string (Demo_ops.Pg_wire.cell_to_json cell)));
      Test.make ~name:"a container's state goes out under its one key, or as an empty object when it never stopped" ~count
        Gen.(oneof [ map (fun reason -> (Demo_ops.Kube_wire.Waiting { reason; message = "m" }, Some "waiting")) Pbt.utf8; map (fun at -> (Demo_ops.Kube_wire.Up { started_at = at }, Some "running")) Pbt.utf8; map (fun code -> (Demo_ops.Kube_wire.Terminated { reason = "r"; exit_code = code; finished_at = "f" }, Some "terminated")) int; return (Demo_ops.Kube_wire.Never, None) ])
        (fun (state, key) -> match (Demo_ops.Kube_wire.container_state_to_json state, key) with `Assoc [ (said, _) ], Some key -> said = key | `Assoc [], None -> true | _ -> false);
      Test.make ~name:"every demo ops and GitHub tool called without a required argument is refused as missing_argument, naming the first it declares" ~count:1 Gen.unit
        (fun () ->
          List.for_all
            (fun (tool : Tool.t) ->
              let required = match tool.schema with `Assoc fields -> (match List.assoc_opt "required" fields with Some (`List keys) -> List.rev_map Yojson.Basic.Util.to_string keys | _ -> []) | _ -> [] in
              match required with
              | [] -> true
              | first :: _ -> (
                  match tool.run (`Assoc []) with
                  | Error { code = "missing_argument"; id = Named key; _ } -> key = first || Test.fail_reportf "%s names %s, not %s" tool.name key first
                  | Ok _ | Error _ -> Test.fail_reportf "%s answers a call without %s" tool.name (String.concat ", " required)))
            (List.concat_map (fun (name, tools) -> if List.mem name [ "pagerduty"; "grafana"; "stripe" ] then [] else tools ()) (Demo_ops.servers world)
            @ List.concat_map (fun (_, tools) -> tools ()) (Demo_github.servers ~root:(Filename.temp_dir "teaide-pbt-demos" "") world)));
      Test.make ~name:"a malformed argument is refused as malformed_arguments, never taken" ~count:(Pbt.count 50)
        Gen.(pair (oneof_list [ "vercel"; "kubernetes"; "postgres"; "aws"; "cloudflare"; "actions"; "docker" ]) (oneof_list ([ `List [ `Null ]; `Assoc [ ("x", `Null) ] ] : Yojson.Basic.t list)))
        (fun (server, bad) ->
          List.for_all
            (fun (tool : Tool.t) ->
              let required = match tool.schema with `Assoc fields -> (match List.assoc_opt "required" fields with Some (`List keys) -> List.map Yojson.Basic.Util.to_string keys | _ -> []) | _ -> [] in
              let fields = match tool.schema with `Assoc fields -> (match List.assoc_opt "properties" fields with Some (`Assoc properties) -> List.map fst properties | _ -> []) | _ -> [] in
              List.for_all
                (fun field ->
                  let typed = match List.assoc_opt field (match tool.schema with `Assoc f -> (match List.assoc_opt "properties" f with Some (`Assoc p) -> p | _ -> []) | _ -> []) with Some (`Assoc s) -> List.assoc_opt "type" s | _ -> None in
                  match typed with
                  | Some (`String ("string" | "integer")) when List.for_all (fun key -> key = field) required -> (
                      match tool.run (`Assoc [ (field, (bad :> Yojson.Safe.t)) ]) with Error { code = "malformed_arguments"; _ } -> true | Ok _ | Error _ -> Test.fail_reportf "%s took %s = %s" tool.name field (Yojson.Basic.to_string bad))
                  | _ -> true)
                fields)
            ((List.assoc server (Demo_ops.servers world)) ()));
    ]
