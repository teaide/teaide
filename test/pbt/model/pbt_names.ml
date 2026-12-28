open QCheck2

(** A model as its provider lists it: a maker, a kind and a version. *)
type listed = { maker : string; kind : string; major : int; minor : int }

let listed =
  Gen.map
    (fun (maker, kind, major, minor) -> { maker; kind; major; minor })
    Gen.(quad (oneof_list [ "claude"; "gpt"; "qwen" ]) (oneof_list [ "opus"; "sonnet"; "haiku"; "astra"; "coder" ]) (int_range 1 12) (int_range 0 12))

let code { maker; kind; major; minor } = Printf.sprintf "%s-%s-%d-%d" maker kind major minor
let candidate one : listed Model_name.candidate = { code = code one; name = Printf.sprintf "%s %d.%d" (String.capitalize_ascii one.kind) one.major one.minor; pick = one }

(** The ways a person calls one: each names its kind and whole version. *)
let calls =
  Gen.oneof_list
    [
      (fun one -> code one);
      (fun { kind; major; minor; _ } -> Printf.sprintf "%s %d.%d" kind major minor);
      (fun { kind; major; minor; _ } -> Printf.sprintf " %s%d.%d " (String.uppercase_ascii kind) major minor);
      (fun { maker; kind; major; minor } -> Printf.sprintf "%s %s %d.%d" (String.capitalize_ascii maker) kind major minor);
    ]

let models = Gen.(pair listed (list_size (int_range 0 12) listed))
let print (one, others) = String.concat ", " (List.map code (one :: others))
let picks = function Model_name.One one -> [ one.pick ] | Several several -> List.map (fun (one : _ Model_name.candidate) -> one.pick) several | Nobody -> []

let () =
  Pbt.run
    [
      Test.make ~name:"names: a model called by its kind and version, however written, is that one, or among the few asked about" ~count:2000
        Gen.(pair models calls)
        ~print:(fun (models, _) -> print models)
        (fun ((one, others), called) ->
          let meant = Model_name.meant (called one) (List.map candidate (others @ [ one ])) in
          let same_version other = other.kind = one.kind && other.major = one.major && other.minor = one.minor in
          List.mem one (picks meant) && List.for_all same_version (picks meant));
      Test.make ~name:"names: a code always means its own model, and one offered twice is one" ~count:1000 models ~print (fun (one, others) ->
          match Model_name.meant (code one) (List.map candidate ((one :: others) @ [ one ])) with
          | One found -> found.pick = one
          | Several _ | Nobody -> false);
      Test.make ~name:"names: a version not offered never becomes another" ~count:1000 models ~print (fun (one, others) ->
          let offered = List.filter (fun other -> not (other.kind = one.kind && other.major = one.major && other.minor = one.minor)) others in
          Model_name.meant (Printf.sprintf "%s %d.%d" one.kind one.major one.minor) (List.map candidate offered) = Nobody);
      Test.make ~name:"names: a kind alone means its newest model, and asks only when several makers have it" ~count:2000 models ~print (fun (one, others) ->
          let offered = List.sort_uniq compare (one :: others) in
          let same = List.filter (fun other -> other.kind = one.kind) offered in
          let makers = List.sort_uniq String.compare (List.map (fun other -> other.maker) same) in
          match (Model_name.meant one.kind (List.map candidate offered), makers) with
          | One found, [ _ ] -> found.pick.kind = one.kind && List.for_all (fun other -> compare (other.major, other.minor) (found.pick.major, found.pick.minor) <= 0) same
          | Several several, _ :: _ :: _ -> List.length several = List.length same
          | (One _ | Several _ | Nobody), _ -> false);
      Test.make ~name:"names: a kind and its first number mean the newest of that number" ~count:2000 models ~print (fun (one, others) ->
          let one = { one with maker = "claude" } in
          let offered = List.sort_uniq compare (one :: List.map (fun other -> { other with maker = "claude" }) others) in
          let same = List.filter (fun other -> other.kind = one.kind && other.major = one.major) offered in
          match Model_name.meant (Printf.sprintf "%s %d" one.kind one.major) (List.map candidate offered) with
          | One found -> List.mem found.pick same && List.for_all (fun other -> other.minor <= found.pick.minor) same
          | Several _ | Nobody -> false);
    ]
