open Jsonkit.Primitives
open Lwt.Syntax

type put_off = { key : string; until : string } [@@deriving json]
type change = { added : Protocol.waiting_source list; dropped : Protocol.waiting_source list; before : Protocol.waiting_source list } [@@deriving json]

type choices = {
  following : Protocol.waiting_source list;
  muted : Protocol.waiting_kind list;
  later : put_off list;
  seen : string;
  change : change option; [@option]
}
[@@deriving json]

(** Whether a followed source answered its last read. *)
type reach = Answered | Unanswered of string

type t = {
  hub : Integration.Hub.t;
  path : string;
  signal : unit Lwt_condition.t;
  lock : Lwt_mutex.t;
  mutable choices : choices;
  mutable feed : Feed.t;
  mutable reached : (Protocol.waiting_source * reach) list;
}

type standing = New [@name "new"] | Earlier [@name "earlier"] [@@deriving json, jsonschema] [@@compact_variants]

type shown = {
  item : Protocol.waiting_item;
  age : string; [@description "How long ago it happened: now, 3 min, 2 h, 4 d, then the day."]
  standing : standing; [@description "new: after what the person last saw; earlier: before it."]
}
[@@deriving json, jsonschema]

type source = {
  source : Protocol.waiting_source;
  title : string;
  count : int;
  problem : string option; [@option] [@description "Why its last read failed, when it did."]
}
[@@deriving json, jsonschema]

type offer = {
  source : Protocol.waiting_source;
  title : string;
  brings : string; [@description "What it brings here, such as Review requests and failed checks."]
}
[@@deriving json, jsonschema]

type listed = {
  items : shown list;
  sources : source list; [@description "The followed sources, in the order they are followed."]
  fresh : int; [@description "How many items are new."]
  change : string option; [@option] [@description "The last change by words, which undo takes back: added Grafana, dropped Stripe."]
  connected : Protocol.waiting_source list; [@description "The sources whose integration is connected now, followed or not."]
  offers : offer list; [@description "Every source Waiting for you reads, with what it brings here."]
}
[@@deriving json, jsonschema]

type keyed = { key : Derived.Words.t [@description "The item's key, as items answers it."] } [@@deriving json, jsonschema]
type muting = { kind : Protocol.waiting_kind [@description "The kind of item to stop showing."] } [@@deriving json, jsonschema]

type following = {
  add : Protocol.waiting_source list option; [@option] [@description "Sources to follow: sentry, github, linear, datadog, stripe, grafana."]
  drop : Protocol.waiting_source list option; [@option] [@description "Sources to stop following."]
}
[@@deriving json, jsonschema]

type refusal = { code : string; key : string } [@@deriving to_json]

let starter : Protocol.waiting_source list = [ From_sentry; From_github; From_linear; From_datadog; From_stripe ]

let create ~hub ~project =
  let path = List.fold_left Filename.concat project [ ".teaide"; "waiting.json" ] in
  let choices =
    match In_channel.with_open_bin path In_channel.input_all with
    | text -> Result.value ~default:{ following = starter; muted = []; later = []; seen = ""; change = None } (Derived.parsed choices_of_json text)
    | exception Sys_error _ -> { following = starter; muted = []; later = []; seen = ""; change = None }
  in
  { hub; path; signal = Lwt_condition.create (); lock = Lwt_mutex.create (); choices; feed = Feed.ordered []; reached = [] }

let call t ~integration ~tool arguments =
  Lwt.map (Result.map_error (fun error -> Yojson.Basic.to_string (Integration.Hub.error_to_json error))) (Integration.Hub.call t.hub ~integration ~tool arguments)

let refresh t =
  Lwt_mutex.with_lock t.lock (fun () ->
      let* read = Lwt_list.map_p (fun source -> Lwt.map (fun answer -> (source, answer)) (Readers.read (call t) source)) t.choices.following in
      t.feed <- Feed.gathered ~kept:t.feed (List.map (fun (source, answer) -> (source, Result.to_option answer)) read);
      t.reached <- List.map (fun (source, answer) -> (source, Result.fold ~ok:(fun _ -> Answered) ~error:(fun why -> Unanswered why) answer)) read;
      Lwt_condition.broadcast t.signal ();
      Lwt.return_unit)

let chose t choices =
  t.choices <- choices;
  (try
     (match Unix.mkdir (Filename.dirname t.path) 0o700 with () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ());
     let fresh = Filename.temp_file ~temp_dir:(Filename.dirname t.path) "waiting" ".json" in
     try
       Out_channel.with_open_bin fresh (fun channel -> Out_channel.output_string channel (Yojson.Basic.to_string (choices_to_json choices)));
       Sys.rename fresh t.path
     with Sys_error _ as failure ->
       Sys.remove fresh;
       raise failure
   with Sys_error _ | Unix.Unix_error _ -> ());
  Lwt_condition.broadcast t.signal ()

let visible t feed =
  Feed.shown ~following:t.choices.following ~muted:t.choices.muted
    ~later:(List.map (fun ({ key; until } : put_off) -> ({ key; until } : Feed.later)) t.choices.later)
    ~now:(Clock.to_rfc3339 (Clock.now ()))
    feed

let showing t (item : Protocol.waiting_item) =
  {
    item;
    age = Option.fold ~none:"" ~some:(Clock.age ~now:(Clock.now ())) (Clock.of_rfc3339 item.at);
    standing = (match String.compare item.at t.choices.seen > 0 with true -> New | false -> Earlier);
  }

let found t key = List.find_opt (fun (item : Protocol.waiting_item) -> item.key = key) (t.feed :> Protocol.waiting_item list)

let refused code key = Lwt.return_error (refusal_to_json { code; key } :> Yojson.Safe.t)

let host t =
  let listing () ~given:_ =
    let items = List.map (showing t) (visible t t.feed :> Protocol.waiting_item list) in
    let counted = Feed.counts (visible t t.feed) in
    let words =
      Option.map
        (fun (change : change) ->
          String.concat ", "
            (List.map (fun source -> "added " ^ Readers.title source) change.added @ List.map (fun source -> "dropped " ^ Readers.title source) change.dropped))
        t.choices.change
    in
    Lwt.return_ok
      (listed_to_json
         {
           items;
           sources =
             List.map
               (fun source ->
                 {
                   source;
                   title = Readers.title source;
                   count = Option.value ~default:0 (List.assoc_opt source counted);
                   problem = Option.bind (List.assoc_opt source t.reached) (function Answered -> None | Unanswered why -> Some why);
                 })
               t.choices.following;
           fresh = List.length (List.filter (fun shown -> shown.standing = New) items);
           change = words;
           connected =
             List.filter
               (fun source ->
                 let name = Protocol.waiting_source_name source in
                 List.exists (fun (summary : Integration.Hub.Summary.t) -> String.equal summary.name name) (Integration.Hub.summaries t.hub)
                 && Option.is_none (Integration.Hub.absent t.hub ~module_name:(Integration.Hub.module_name name)))
               Protocol.all_of_waiting_source;
           offers =
             List.map
               (fun source ->
                 {
                   source;
                   title = Readers.title source;
                   brings =
                     (match (source : Protocol.waiting_source) with
                     | From_sentry -> "New issues and regressions"
                     | From_github -> "Review requests and failed checks"
                     | From_linear -> "Issues assigned to you"
                     | From_grafana -> "Alerts that start firing"
                     | From_datadog -> "Monitors that start alerting"
                     | From_stripe -> "Failed payments");
                 })
               Protocol.all_of_waiting_source;
         }
        :> Yojson.Safe.t)
  in
  let detail ({ key } : keyed) ~given:_ =
    let key = Derived.Words.said key in
    Option.fold ~none:(refused "unknown_item" key)
      ~some:(fun item -> Lwt.map (fun item -> Ok (shown_to_json (showing t item) :> Yojson.Safe.t)) (Readers.detailed (call t) item))
      (found t key)
  in
  let done_ () = Lwt.return_ok (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t) in
  let seen () ~given:_ =
    chose t { t.choices with seen = List.fold_left (fun newest (item : Protocol.waiting_item) -> max newest item.at) t.choices.seen (visible t t.feed :> Protocol.waiting_item list) };
    done_ ()
  in
  let later ({ key } : keyed) ~given:_ =
    let key = Derived.Words.said key in
    Option.fold ~none:(refused "unknown_item" key)
      ~some:(fun _ ->
        chose t
          {
            t.choices with
            later = { key; until = Clock.to_rfc3339 (Clock.of_seconds ((Clock.now () :> float) +. (4. *. 3600.))) } :: List.filter (fun (put : put_off) -> put.key <> key) t.choices.later;
          };
        done_ ())
      (found t key)
  in
  let mute ({ kind } : muting) ~given:_ =
    chose t { t.choices with muted = kind :: List.filter (fun muted -> muted <> kind) t.choices.muted };
    done_ ()
  in
  let follow ({ add; drop } : following) ~given:_ =
    let before = t.choices.following in
    let dropped = List.filter (fun source -> List.mem source before) (Option.value ~default:[] drop) in
    let added = List.sort_uniq compare (List.filter (fun source -> not (List.mem source before) && not (List.mem source dropped)) (Option.value ~default:[] add)) in
    chose t { t.choices with following = List.filter (fun source -> not (List.mem source dropped)) before @ added; change = Some { added; dropped; before } };
    Lwt.async (fun () -> refresh t);
    done_ ()
  in
  let undo () ~given:_ =
    Option.iter
      (fun (change : change) ->
        chose t { t.choices with following = change.before; change = None };
        Lwt.async (fun () -> refresh t))
      t.choices.change;
    done_ ()
  in
  let keyed = { Derived.schema = keyed_jsonschema; of_json = keyed_of_json } in
  Integration.Hub.host t.hub ~name:"waiting" ~title:"Waiting for you" ~category:"TeaIDE"
    ~changed:(fun () -> Lwt.pick [ Lwt_condition.wait t.signal; Integration.Hub.changed t.hub ])
    [
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"items"
        ~about:
          "What waits for the person from every integration they follow here (Sentry's new issues, GitHub's review requests, failed checks, \
           mentions and assignments, Linear's issues assigned to them, Datadog's monitors in alert, Stripe's failed payments, Grafana's firing \
           alerts), newest first: {items: [{item: {key, kind, source, scope, title, meta, at, link, detail}, age, standing}], sources: [{source, \
           title, count, problem}], fresh, change, connected: the sources whose integration is connected now, offers: [{source, title, \
           brings}] for every source}."
        ~answer:listed_jsonschema Reads Derived.nothing listing;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"detail" ~about:"One item with its detail: the error's stack, the failing job's log, the issue's text."
        ~answer:shown_jsonschema Reads keyed detail;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"seen" ~about:"Marks everything shown now as seen, so nothing is new." Changes Derived.nothing seen;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"later" ~about:"Puts one item off for four hours." Changes keyed later;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"mute" ~about:"Stops showing items of one kind." Changes { Derived.schema = muting_jsonschema; of_json = muting_of_json } mute;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"follow"
        ~about:"Follows more sources or stops following some, as the person's words ask; undo takes the change back."
        Changes
        { Derived.schema = following_jsonschema; of_json = following_of_json }
        follow;
      Integration.Hub.typed ~touches:(Fun.const Integration.Touch.Nothing) ~name:"undo" ~about:"Takes back the last change of the followed sources." Changes Derived.nothing undo;
    ]

let run t ~arrived =
  let every = Option.value ~default:60. (Option.bind (Sys.getenv_opt "TEAIDE_WAITING_EVERY") float_of_string_opt) in
  let answered () = List.filter_map (function source, Answered -> Some source | _, Unanswered _ -> None) t.reached in
  let rec loop before heard =
    let* () = refresh t in
    let fresh = visible t (Feed.ordered (Feed.arrived ~before ~answered:heard t.feed)) in
    let snapshot = t.feed and reached = answered () in
    let* () = Lwt.catch (fun () -> arrived (fresh :> Protocol.waiting_item list)) (fun _ -> Lwt.return_unit) in
    let* () = Lwt_unix.sleep every in
    loop snapshot (reached @ List.filter (fun source -> List.mem source t.choices.following && not (List.mem source reached)) heard)
  in
  let* () = Integration.Hub.connected t.hub in
  loop t.feed []

let attached t key =
  Option.fold ~none:(Lwt.return_error ("Nothing waits under " ^ key ^ "."))
    ~some:(fun item ->
      Lwt.map
        (fun (item : Protocol.waiting_item) ->
          let named = Readers.title item.source ^ " · " ^ item.title in
          Ok
            ( ({ name = Readers.clipped (Utf8.Size.bytes 100) named;
                 media = Attachments.item_media;
                 data = Base64.encode_string (Yojson.Basic.to_string (Protocol.waiting_item_to_json item)) }
                : Protocol.chat_upload),
              Readers.words item.kind ))
        (Readers.detailed (call t) item))
    (found t key)
