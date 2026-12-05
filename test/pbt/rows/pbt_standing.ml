open QCheck2

(** Which config folder an event names: this core's, another, or none (an entry older than config identities). *)
type named = Mine | Other | Old

(** Where an event puts the widget's file. *)
type folder = In_mine | In_other | In_project

(** One journal event about the widget [W]. *)
type step =
  | Made of { named : named; folder : folder; kept : [ `Kept | `Unkept ] }
  | Installed of { named : named; folder : folder }
  | Live
  | Dropped_by of [ `Mine | `Other | `Everyone ]

let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-pbt-standing-%d" (Unix.getpid ()))
let project = Filename.concat scratch "project"

let fresh =
  let counter = ref 0 in
  fun () ->
    incr counter;
    Filename.concat scratch (Printf.sprintf "config-%d" !counter)

let mine = Widgets.Config_folder.opened (fresh ())
let id named = match named with Mine -> Some (Widgets.Config_folder.id mine) | Other -> Some "another-config" | Old -> None

let path folder =
  match folder with
  | In_mine -> List.fold_left Filename.concat (Widgets.Config_folder.folder mine) [ "widgets"; "W.elm" ]
  | In_other -> "/elsewhere/config/widgets/W.elm"
  | In_project -> List.fold_left Filename.concat project [ "widgets"; "W.elm" ]

let step =
  let open Gen in
  let named = oneof_list [ Mine; Other; Old ] and folder = oneof_list [ In_mine; In_other; In_project ] in
  oneof
    [
      map3 (fun named folder kept -> Made { named; folder; kept }) named folder (oneof_list [ `Kept; `Unkept ]);
      map2 (fun named folder -> Installed { named; folder }) named folder;
      pure Live;
      map (fun by -> Dropped_by by) (oneof_list [ `Mine; `Other; `Everyone ]);
    ]

let listed hosting steps =
  let body = function
    | Made { named; folder; kept } ->
        Protocol.Widget_made
          { goal = Goal_id "g1"; widget = Widget_id "W"; path = path folder; previous = None; source = (match kept with `Kept -> Some "module W" | `Unkept -> None); config = id named }
    | Installed { named; folder } -> Widget_installed { widget = Widget_id "W"; title = "W"; source = ""; path = Some (path folder); config = id named }
    | Live -> Widget_live { widget = Widget_id "W"; shape = Card_shape; parts = [] }
    | Dropped_by `Mine -> Widget_dropped { widget = Widget_id "W"; config = id Mine }
    | Dropped_by `Other -> Widget_dropped { widget = Widget_id "W"; config = id Other }
    | Dropped_by `Everyone -> Widget_dropped { widget = Widget_id "W"; config = None }
  in
  let here : Widgets.Standing.here = { config = mine; project; present = (fun _ -> Absent) } in
  let events = List.mapi (fun at step -> { Protocol.seq = at + 1; ts = float_of_int at; session = Session_id "s"; body = body step }) steps in
  let widgets = List.assoc "widgets" (Widgets.Rows.sources ~standing:(fun (hosted : Widgets.Rows.hosted) -> Widgets.Standing.of_place here ~name:hosted.name hosting hosted.place) events) in
  List.find_map
    (fun entry -> Yojson.Safe.Util.(match to_string_option (member "name" entry) with Some "W" -> to_string_option (member "built" entry) | _ -> None))
    (Yojson.Safe.Util.to_list widgets)

let shown = Print.(list (fun step -> match step with Made _ -> "made" | Installed _ -> "installed" | Live -> "live" | Dropped_by _ -> "dropped"))

let () =
  Pbt.run
    [
      Test.make ~name:"config identity: a folder's id is written once and read back the same; two folders never share one" ~count:(Pbt.count 30) Gen.unit (fun () ->
          let one = fresh () and two = fresh () in
          let first = Widgets.Config_folder.opened one in
          let again = Widgets.Config_folder.opened one in
          let other = Widgets.Config_folder.opened two in
          let stored = String.trim (In_channel.with_open_bin (Filename.concat one "config-id") In_channel.input_all) in
          Widgets.Config_folder.id first = Widgets.Config_folder.id again
          && Widgets.Config_folder.id first = stored
          && Widgets.Config_folder.id first <> Widgets.Config_folder.id other);
      Test.make ~name:"D99: a widget this core does not host never lists as running: gone, made elsewhere, or dropped" ~count:(Pbt.count 500) ~print:shown
        Gen.(list_size (int_range 1 8) step)
        (fun steps -> match listed Not_hosted steps with None | Some ("gone" | "elsewhere" | "dropped") -> true | Some built -> Test.fail_reportf "listed as %s" built);
      Test.make ~name:"D99: where the core does not host it, the last event that placed it decides: another config is elsewhere, this one's is gone, an old entry is gone only in the project"
        ~count:(Pbt.count 500) ~print:shown
        Gen.(list_size (int_range 1 8) step)
        (fun steps ->
          let listing =
            List.fold_left
              (fun listing step ->
                let placed, dropped = Option.value ~default:(None, `Kept_in) listing in
                match step with
                | Made { named; folder; _ } -> Some (Some (named, folder), `Kept_in)
                | Installed { named; folder } -> Some (Some (named, folder), dropped)
                | Live | Dropped_by `Other -> Some (placed, dropped)
                | Dropped_by `Mine -> Some (placed, `Dropped)
                | Dropped_by `Everyone -> None)
              None steps
          in
          let expected =
            Option.map
              (fun (placed, dropped) ->
                match (dropped, placed) with
                | `Dropped, _ -> "dropped"
                | `Kept_in, Some (Other, _) -> "elsewhere"
                | `Kept_in, Some (Mine, _) -> "gone"
                | `Kept_in, Some (Old, In_project) -> "gone"
                | `Kept_in, Some (Old, (In_mine | In_other)) -> "elsewhere"
                | `Kept_in, None -> "gone")
              listing
          in
          listed Not_hosted steps = expected || Test.fail_reportf "listed %s" (Option.value ~default:"nothing" (listed Not_hosted steps)));
      Test.make ~name:"D99: a widget the core hosts lists as it builds, unless this config dropped it since it was last made; another config's drop hides nothing"
        ~count:(Pbt.count 500) ~print:shown
        Gen.(list_size (int_range 1 8) step)
        (fun steps ->
          let dropped =
            List.fold_left (fun dropped step -> match step with Made _ | Dropped_by `Everyone -> `Kept_in | Dropped_by `Mine -> `Dropped | Installed _ | Live | Dropped_by `Other -> dropped) `Kept_in steps
          in
          match (dropped, listed Hosted_here steps) with
          | `Dropped, (Some "dropped" | None) | `Kept_in, (Some ("live" | "building") | None) -> true
          | _, built -> Test.fail_reportf "listed %s" (Option.value ~default:"nothing" built));
      Test.make ~name:"D99: what is gone or elsewhere can come back only from a kept source or the other folder's file" ~count:(Pbt.count 300)
        Gen.(quad (oneof_list [ Mine; Other; Old ]) (oneof_list [ In_mine; In_other; In_project ]) (oneof_list [ `Kept; `Unkept ]) (oneof_list [ Widgets.Standing.Present; Absent ]))
        (fun (named, folder, kept, present) ->
          let here : Widgets.Standing.here = { config = mine; project; present = (fun _ -> present) } in
          let place : Widgets.Standing.place = { config = id named; path = Some (path folder); source = (match kept with `Kept -> Some "module W" | `Unkept -> None); dropped = [] } in
          match (Widgets.Standing.of_place here ~name:"W" Not_hosted place, kept, present) with
          | Gone { recovery = Recoverable; _ }, `Kept, _ | Gone { recovery = Unrecoverable; _ }, `Unkept, _ -> true
          | Elsewhere { recovery = Recoverable; _ }, `Kept, _ | Elsewhere { recovery = Recoverable; _ }, `Unkept, Present -> true
          | Elsewhere { recovery = Unrecoverable; _ }, `Unkept, Absent -> true
          | (Gone _ | Elsewhere _ | Here | Dropped), _, _ -> Test.fail_report "recovery does not follow the kept source and the other file");
    ]
