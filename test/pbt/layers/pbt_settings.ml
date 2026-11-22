(* The settings scope laws of the workspace program (docs/os.md §2.2): composing scopes is associative with an
   identity and idempotent, the higher scope wins per key (a cleared key shadows the scopes under it), and a locked
   key resolves to the lock whatever the scopes say. *)
open QCheck2

let keys = [ "editor.fontSize"; "statusBar.hidden"; "theme"; "agents.budget"; "layout.default" ]
let entry = Gen.(oneof_weighted [ (3, map (fun n -> Layers.Settings.Set (`Int n)) (int_range 0 4)); (1, pure Layers.Settings.Cleared) ])
let settings = Gen.(map Layers.Settings.of_list (list_size (int_range 0 6) (pair (oneof_list keys) entry)))

let print settings =
  "{"
  ^ String.concat ", "
      (List.map
         (fun (key, entry) -> key ^ "=" ^ match entry with Layers.Settings.Set value -> Yojson.Safe.to_string value | Cleared -> "cleared")
         (Layers.Settings.bindings settings))
  ^ "}"

let same a b = Layers.Settings.bindings a = Layers.Settings.bindings b
let resolved ~locks settings = List.map (fun key -> (key, Layers.Settings.resolve ~locks settings key)) keys

let () =
  Pbt.run
    [
      Test.make ~name:"scopes compose associatively" ~count:(Pbt.count 1000) ~print:Print.(triple print print print) Gen.(triple settings settings settings)
        (fun (a, b, c) -> same (Layers.Settings.over ~top:a (Layers.Settings.over ~top:b c)) (Layers.Settings.over ~top:(Layers.Settings.over ~top:a b) c));
      Test.make ~name:"no settings is the identity on either side" ~count:(Pbt.count 1000) ~print settings (fun a ->
          same (Layers.Settings.over ~top:Layers.Settings.empty a) a && same (Layers.Settings.over ~top:a Layers.Settings.empty) a);
      Test.make ~name:"a scope over itself is itself" ~count:(Pbt.count 1000) ~print settings (fun a -> same (Layers.Settings.over ~top:a a) a);
      Test.make ~name:"the higher scope wins per key; a key it clears resolves to nothing; a key it does not name falls through"
        ~count:(Pbt.count 1000) ~print:Print.(pair print print) Gen.(pair settings settings)
        (fun (top, below) ->
          List.for_all
            (fun key ->
              Layers.Settings.resolve ~locks:Layers.Settings.empty (Layers.Settings.over ~top below) key
              =
              match List.assoc_opt key (Layers.Settings.bindings top) with
              | Some (Set value) -> Some value
              | Some Cleared -> None
              | None -> Layers.Settings.resolve ~locks:Layers.Settings.empty below key)
            keys);
      Test.make ~name:"a locked key resolves to the lock whatever the scopes say; the others as without locks"
        ~count:(Pbt.count 1000) ~print:Print.(triple print print print) Gen.(triple settings settings settings)
        (fun (locks, top, below) ->
          let stacked = Layers.Settings.over ~top below in
          List.for_all
            (fun (key, found) ->
              found
              =
              match List.assoc_opt key (Layers.Settings.bindings locks) with
              | Some (Set value) -> Some value
              | Some Cleared -> None
              | None -> Layers.Settings.resolve ~locks:Layers.Settings.empty stacked key)
            (resolved ~locks stacked));
      Test.make ~name:"resolved lists exactly the keys that resolve to a value" ~count:(Pbt.count 1000) ~print:Print.(pair print print) Gen.(pair settings settings)
        (fun (locks, scopes) ->
          Layers.Settings.resolved ~locks scopes
          = List.filter_map (fun (key, found) -> Option.map (fun value -> (key, value)) found) (List.sort compare (resolved ~locks scopes)));
      Test.make ~name:"a settings file reads back: null clears a key" ~count:(Pbt.count 500) ~print settings (fun settings ->
          let json = `Assoc (List.map (fun (key, entry) -> (key, match entry with Layers.Settings.Set value -> value | Cleared -> `Null)) (Layers.Settings.bindings settings)) in
          match Layers.Settings.of_json json with Ok read -> same read settings | Error _ -> false);
    ]
