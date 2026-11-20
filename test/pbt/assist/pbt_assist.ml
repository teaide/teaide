open QCheck2

let segment = Gen.(map (String.concat "") (list_size (int_range 1 3) (oneof_list [ "a"; "b"; "c"; "x"; "-"; "_"; "é" ])))
let path = Gen.(map (String.concat "/") (list_size (int_range 1 4) segment))
let file = Gen.(map2 (fun folders name -> String.concat "/" (folders @ [ name ^ ".ts" ])) (list_size (int_range 0 3) segment) segment)

let glob text =
  match Assist.Glob.parse text with Ok glob -> glob | Error (`Glob _) -> Test.fail_reportf "the glob %S did not parse" text

let matches text path = Assist.Glob.test (glob text) path = `Match

let event seq body : Protocol.event = { seq; ts = float_of_int seq; session = Session_id "s"; body }

let kind = Gen.oneof_list Assist.Notice.kinds

(** A viewer's setting, or something else that happened, as the log could hold it. *)
let happening =
  Gen.(
    oneof
      [
        map3
          (fun viewer kind choice -> Protocol.Viewer_set { viewer; setting = Set_notify { kind; choice } })
          (oneof_list [ "a"; "b" ]) kind
          (oneof_list [ Protocol.Notify_on; Notify_off ]);
        map2 (fun viewer mode -> Protocol.Viewer_set { viewer; setting = Set_mode { mode } }) (oneof_list [ "a"; "b" ]) (oneof_list [ Protocol.Goal_mode; Ask_mode ]);
        map2 (fun viewer seq -> Protocol.Viewer_set { viewer; setting = Set_seen { seq } }) (oneof_list [ "a"; "b" ]) (int_range 0 50);
        map (fun text -> Protocol.Goal_created { goal = Goal_id "g1"; text }) Pbt.utf8;
      ])

let parsed json =
  match Assist.Context.parse json with Ok items -> items | Error (`Context _) -> Test.fail_reportf "%s did not parse" (Yojson.Safe.to_string json)

let () =
  Pbt.run
    [
      Test.make ~name:"a path written as a glob matches that path and no other" ~count:(Pbt.count 500)
        ~print:Print.(pair string string)
        Gen.(pair path path)
        (fun (one, other) ->
          matches one one && matches ("./" ^ one) one
          && (one = other || (not (String.contains one '/')) && Filename.basename other = one || not (matches one other)));
      Test.make ~name:"** spans folders, folder/** matches exactly what lies under the folder" ~count:(Pbt.count 500)
        ~print:Print.(pair string string)
        Gen.(pair path file)
        (fun (folder, inside) ->
          matches "**" inside
          && matches (folder ^ "/**") (folder ^ "/" ^ inside)
          && (String.starts_with ~prefix:(folder ^ "/") inside || not (matches (folder ^ "/**") inside)));
      Test.make ~name:"* stands for one segment, never across a slash" ~count:(Pbt.count 500) ~print:Print.string file (fun file ->
          let parts = String.split_on_char '/' file in
          let starred = List.mapi (fun index part -> if index = 0 then "*" else part) parts in
          matches (String.concat "/" starred) file
          && (List.length parts < 2 || not (matches (String.concat "/" starred) ("x/" ^ file))));
      Test.make ~name:"a pattern without a slash matches the file name in any folder" ~count:(Pbt.count 300) ~print:Print.string file (fun file ->
          let name = List.nth (String.split_on_char '/' file) (List.length (String.split_on_char '/' file) - 1) in
          matches name file && matches "*.ts" file && not (matches "*.js" file));
      Test.make ~name:"{a,b} matches what either part matches" ~count:(Pbt.count 300)
        ~print:Print.(triple string string string)
        Gen.(triple segment segment file)
        (fun (one, other, file) ->
          let folder = Filename.dirname file and name = Filename.basename file in
          let braced = Printf.sprintf "{%s,%s}/%s" one other name in
          let direct = matches braced file and either = matches (one ^ "/" ^ name) file || matches (other ^ "/" ^ name) file in
          direct = either && (folder <> one || direct));
      Test.make ~name:"a file gets the AGENTS.md of each folder above it, the deepest last, and no other" ~count:(Pbt.count 300)
        ~print:Print.(pair (list string) string)
        Gen.(pair (list_size (int_range 0 8) path) file)
        (fun (folders, touched) ->
          let folders = List.sort_uniq compare folders in
          let rules =
            Assist.Rules.read ~path:"AGENTS.md" "root rules"
            :: List.map (fun folder -> Assist.Rules.read ~path:(folder ^ "/AGENTS.md") ("rules for " ^ folder)) folders
          in
          let applied = Assist.Rules.applying ~cap:1_000_000 ~touching:[ touched ] rules in
          let nested = List.filter_map (fun (applied : Assist.Rules.applied) -> match applied.reason with Inside { directory; _ } -> Some directory | _ -> None) applied in
          let above = List.filter (fun folder -> String.starts_with ~prefix:(folder ^ "/") touched) folders in
          let depth folder = List.length (String.split_on_char '/' folder) in
          let rec ascending = function shallower :: (deeper :: _ as rest) -> depth shallower <= depth deeper && ascending rest | [ _ ] | [] -> true in
          List.sort compare nested = List.sort compare above
          && (match applied with first :: _ -> first.rule.path = "AGENTS.md" | [] -> false)
          && ascending nested);
      Test.make ~name:"rules fit the cap from the most specific down, each once" ~count:(Pbt.count 500)
        ~print:Print.(triple (list string) int (list string))
        Gen.(triple (list_size (int_range 0 6) path) (int_range 0 400) (list_size (int_range 1 6) (string_size ~gen:(char_range 'a' 'f') (int_range 1 120))))
        (fun (folders, cap, bodies) ->
          let folders = List.sort_uniq compare folders in
          let body index = List.nth bodies (index mod List.length bodies) in
          let rules =
            Assist.Rules.read ~path:"AGENTS.md" (body 0)
            :: List.mapi (fun index folder -> Assist.Rules.read ~path:(folder ^ "/AGENTS.md") (body (index + 1))) folders
          in
          let touching = List.map (fun folder -> folder ^ "/file.ts") folders in
          let applied = Assist.Rules.applying ~cap ~touching rules in
          let kept = List.fold_left (fun sum (applied : Assist.Rules.applied) -> sum + String.length applied.text) 0 applied in
          let bodies = List.map (fun (applied : Assist.Rules.applied) -> applied.rule.body) applied in
          let rec settled = function
            | [] -> true
            | (applied : Assist.Rules.applied) :: specific -> (
                match applied.fit with
                | Left_out -> settled specific
                | Whole | Clipped _ -> List.for_all (fun (more : Assist.Rules.applied) -> more.fit = Protocol.Whole) specific)
          in
          kept <= cap
          && List.length (List.sort_uniq compare bodies) = List.length bodies
          && settled applied
          && List.for_all
               (fun (applied : Assist.Rules.applied) ->
                 match applied.fit with
                 | Whole -> applied.text = applied.rule.body
                 | Clipped { kept; total } -> kept = String.length applied.text && total = String.length applied.rule.body && String.starts_with ~prefix:applied.text applied.rule.body
                 | Left_out -> applied.text = "")
               applied);
      Test.make ~name:"context items keep their order, fit both caps and are cut on a character" ~count:(Pbt.count 500)
        ~print:Print.(list string)
        Gen.(list_size (int_range 0 8) (oneof [ Pbt.utf8; map (fun n -> String.make n 'x' ^ "é") (int_range 0 20_000) ]))
        (fun texts ->
          let items = parsed (`List (List.mapi (fun index _ -> `Assoc [ ("kind", `String "file"); ("path", `String (Printf.sprintf "f%d.txt" index)) ]) texts)) in
          let resolved = Assist.Context.capped (List.combine items texts) in
          let total = List.fold_left (fun sum (resolved : Assist.Context.resolved) -> sum + String.length resolved.text) 0 resolved in
          total <= Assist.Context.total_cap
          && List.map (fun (resolved : Assist.Context.resolved) -> resolved.item) resolved = items
          && List.for_all2
               (fun (resolved : Assist.Context.resolved) whole ->
                 String.length resolved.text <= Assist.Context.item_cap
                 && String.starts_with ~prefix:resolved.text whole
                 && (not (String.is_valid_utf_8 whole) || String.is_valid_utf_8 resolved.text)
                 &&
                 match resolved.fit with
                 | Whole -> resolved.text = whole
                 | Clipped { kept; total } -> kept = String.length resolved.text && total = String.length whole && kept < total
                 | Left_out -> resolved.text = "" && whole <> "")
               resolved texts);
      Test.make ~name:"a context path outside the project or a backwards range is refused, the rest parse" ~count:(Pbt.count 300)
        ~print:Print.(triple string int int)
        Gen.(triple path (int_range (-3) 40) (int_range (-3) 40))
        (fun (inside, first, last) ->
          let item path = `List [ `Assoc [ ("kind", `String "lines"); ("path", `String path); ("first", `Int first); ("last", `Int last) ] ] in
          let outside = match Assist.Context.parse (item ("../" ^ inside)) with Error (`Context (Outside _)) -> true | _ -> false in
          let absolute = match Assist.Context.parse (item ("/" ^ inside)) with Error (`Context (Outside _ | Malformed _)) -> true | _ -> false in
          let kept = match Assist.Context.parse (item inside) with Ok [ Lines { path; _ } ] -> path = inside | Ok _ -> false | Error _ -> first < 1 || last < first in
          outside && absolute && kept);
      Test.make ~name:"a viewer's choices fold to the last choice per kind, the last mode and the furthest read" ~count:(Pbt.count 500)
        ~print:(fun bodies -> Yojson.Safe.to_string (`List (List.mapi (fun index body -> Protocol.event_to_json (event (index + 1) body)) bodies)))
        Gen.(list_size (int_range 0 30) happening)
        (fun bodies ->
          let events = List.mapi (fun index body -> event (index + 1) body) bodies in
          let mine = List.filter_map (function Protocol.Viewer_set { viewer = "a"; setting } -> Some setting | _ -> None) bodies in
          let viewer = Assist.Viewer.fold ~viewer:"a" events in
          let last_mode = List.fold_left (fun mode -> function Protocol.Set_mode { mode } -> mode | _ -> mode) Protocol.Goal_mode mine in
          let furthest = List.fold_left (fun seen -> function Protocol.Set_seen { seq } -> max seen seq | _ -> seen) 0 mine in
          let choice kind =
            List.fold_left (fun choice -> function Protocol.Set_notify { kind = set; choice = chosen } when set = kind -> chosen | _ -> choice) Protocol.Notify_on mine
          in
          viewer.mode = last_mode && viewer.seen = furthest
          && List.for_all (fun kind -> Assist.Viewer.wanted viewer kind = choice kind) Assist.Notice.kinds
          && Assist.Viewer.fold ~viewer:"a" (List.filter (function { Protocol.body = Viewer_set { viewer = "b"; _ }; _ } -> false | _ -> true) events) = viewer);
    ]
