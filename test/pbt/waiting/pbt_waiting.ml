open QCheck2

let count = Pbt.count 500

let kinds : Protocol.waiting_kind list =
  [ New_sentry_issue; Review_requested; Checks_failed; Mentioned; Assigned_on_github; Assigned_on_linear; Monitor_alerting; Payment_failed; Alert_firing ]

let sources : Protocol.waiting_source list = [ From_sentry; From_github; From_linear; From_datadog; From_stripe; From_grafana ]

let source_of : Protocol.waiting_kind -> Protocol.waiting_source = function
  | New_sentry_issue -> From_sentry
  | Review_requested | Checks_failed | Mentioned | Assigned_on_github -> From_github
  | Assigned_on_linear -> From_linear
  | Monitor_alerting -> From_datadog
  | Payment_failed -> From_stripe
  | Alert_firing -> From_grafana

let instant = Gen.(map (fun seconds -> Waiting.Clock.to_rfc3339 (Waiting.Clock.of_seconds (float_of_int seconds))) (int_range 1_700_000_000 1_800_000_000))

let item =
  Gen.(
    map
      (fun (kind, key, at, title) : Protocol.waiting_item ->
        let source = source_of kind in
        { key = Protocol.waiting_source_name source ^ ":" ^ string_of_int key; kind; source; scope = "s"; title; meta = ""; at; link = ""; detail = [] })
      (quad (oneof_list kinds) (int_range 0 12) (oneof [ instant; oneof_list [ "2026-11-18T09:58:40Z"; "2026-11-18T09:58:41Z" ] ]) (oneof_list [ "a"; "b"; "c" ])))

let items = Gen.(list_size (int_range 0 30) item)
let print_items list = String.concat "; " (List.map (fun (item : Protocol.waiting_item) -> item.key ^ "@" ^ item.at ^ ":" ^ item.title) list)
let keys list = List.map (fun (item : Protocol.waiting_item) -> item.key) list
let view feed = (feed : Waiting.Feed.t :> Protocol.waiting_item list)

let rec sorted = function
  | (a : Protocol.waiting_item) :: (b :: _ as rest) -> (String.compare a.at b.at > 0 || (a.at = b.at && String.compare a.key b.key < 0)) && sorted rest
  | [ _ ] | [] -> true

let newest list key =
  List.fold_left (fun best (item : Protocol.waiting_item) -> if item.key = key && String.compare item.at best > 0 then item.at else best) "" list

let tests =
  [
    Test.make ~name:"ordered: each key once, newest first with ties by key, every key kept in its newest time" ~count ~print:print_items items (fun list ->
        let merged = view (Waiting.Feed.ordered list) in
        sorted merged
        && List.length (List.sort_uniq compare (keys merged)) = List.length merged
        && List.sort_uniq compare (keys merged) = List.sort_uniq compare (keys list)
        && List.for_all (fun (item : Protocol.waiting_item) -> item.at = newest list item.key) merged);
    Test.make ~name:"ordered is idempotent and does not depend on the order things arrived in" ~count ~print:print_items items (fun list ->
        let once = Waiting.Feed.ordered list in
        view (Waiting.Feed.ordered (view once)) = view once
        && keys (view (Waiting.Feed.ordered (List.rev list))) = keys (view once));
    Test.make ~name:"gathered: an answer replaces its source, a failed read keeps it, an unread source stays as it was" ~count
      ~print:(fun (kept, fresh, failed) -> print_items kept ^ " | " ^ print_items fresh ^ " | " ^ String.concat "," (List.map Protocol.waiting_source_name failed))
      Gen.(triple items items (list_size (int_range 0 3) (oneof_list sources)))
      (fun (kept, fresh, failed) ->
        let kept = Waiting.Feed.ordered kept in
        let answered = List.sort_uniq compare (List.filter (fun source -> not (List.mem source failed)) (List.map (fun (item : Protocol.waiting_item) -> item.source) fresh)) in
        let read = List.map (fun source -> (source, Some (List.filter (fun (item : Protocol.waiting_item) -> item.source = source) fresh))) answered @ List.map (fun source -> (source, None)) failed in
        let merged = view (Waiting.Feed.gathered ~kept read) in
        let of_source source list = List.filter (fun (item : Protocol.waiting_item) -> item.source = source) list in
        sorted merged
        && List.for_all
             (fun source ->
               let expected =
                 match List.mem source answered with
                 | true -> view (Waiting.Feed.ordered (of_source source fresh))
                 | false -> of_source source (view kept)
               in
               keys (of_source source merged) = keys expected)
             sources);
    Test.make ~name:"shown: only followed sources, no muted kind, nothing put off past now; counts add up to what is shown" ~count
      ~print:(fun (list, _, _, _) -> print_items list)
      Gen.(quad items (list_size (int_range 0 6) (oneof_list sources)) (list_size (int_range 0 3) (oneof_list kinds)) (list_size (int_range 0 4) (pair (int_range 0 12) instant)))
      (fun (list, following, muted, puts) ->
        let now = Waiting.Clock.to_rfc3339 (Waiting.Clock.of_seconds 1_750_000_000.) in
        let later = List.map (fun (key, until) -> { Waiting.Feed.key = "github:" ^ string_of_int key; until }) puts in
        let feed = Waiting.Feed.ordered list in
        let shown = view (Waiting.Feed.shown ~following ~muted ~later ~now feed) in
        let hidden (item : Protocol.waiting_item) =
          (not (List.mem item.source following)) || List.mem item.kind muted
          || List.exists (fun (put : Waiting.Feed.later) -> put.key = item.key && String.compare put.until now > 0) later
        in
        List.for_all (fun item -> not (hidden item)) shown
        && List.for_all (fun item -> hidden item || List.mem item shown) (view feed)
        && List.fold_left (fun sum (_, n) -> sum + n) 0 (Waiting.Feed.counts (Waiting.Feed.shown ~following ~muted ~later ~now feed)) = List.length shown);
    Test.make ~name:"arrived: only new keys of sources read before, nothing when nothing changed, a first read brings nothing" ~count
      ~print:(fun (before, after, _) -> print_items before ^ " | " ^ print_items after)
      Gen.(triple items items (list_size (int_range 0 6) (oneof_list sources)))
      (fun (before, after, answered) ->
        let before = Waiting.Feed.ordered before and after = Waiting.Feed.ordered after in
        let arrived = Waiting.Feed.arrived ~before ~answered after in
        List.for_all (fun (item : Protocol.waiting_item) -> List.mem item (view after) && List.mem item.source answered && not (List.mem item.key (keys (view before)))) arrived
        && List.for_all
             (fun (item : Protocol.waiting_item) -> List.mem item arrived || (not (List.mem item.source answered)) || List.mem item.key (keys (view before)))
             (view after)
        && Waiting.Feed.arrived ~before:after ~answered after = []
        && Waiting.Feed.arrived ~before ~answered:[] after = []);
    Test.make ~name:"the clock reads back what it writes, and its text sorts as time does" ~count
      Gen.(pair (int_range 0 4_000_000_000) (int_range 0 4_000_000_000))
      (fun (a, b) ->
        let written seconds = Waiting.Clock.to_rfc3339 (Waiting.Clock.of_seconds (float_of_int seconds)) in
        Option.map (fun (read : Waiting.Clock.t) -> (read :> float)) (Waiting.Clock.of_rfc3339 (written a)) = Some (float_of_int a)
        && compare a b = compare (written a) (written b));
    Test.make ~name:"an instant written with an offset is the same instant, and a day no month has is none" ~count
      ~print:Print.(triple int int int)
      Gen.(triple (int_range 0 4_000_000_000) (int_range (-23) 23) (int_range 0 59))
      (fun (at, hours, minutes) ->
        let ahead = (hours * 3600) + if hours < 0 then -minutes * 60 else minutes * 60 in
        let local = Waiting.Clock.to_rfc3339 (Waiting.Clock.of_seconds (float_of_int (at + ahead))) in
        let written = Printf.sprintf "%s.25%s%02d:%02d" (String.sub local 0 19) (if hours < 0 then "-" else "+") (abs hours) minutes in
        let day_after = String.sub local 0 8 ^ Printf.sprintf "%02dT00:00:00Z" (1 + int_of_string ("0u" ^ String.sub local 8 2)) in
        Option.map (fun (read : Waiting.Clock.t) -> (read :> float)) (Waiting.Clock.of_rfc3339 written) = Some (float_of_int at)
        && Option.fold ~none:true ~some:(fun read -> String.equal (Waiting.Clock.to_rfc3339 read) day_after) (Waiting.Clock.of_rfc3339 day_after));
    Test.make ~name:"an amount keeps every digit Stripe sent, with as many after the point as the currency has" ~count
      ~print:Print.(pair (pair string int) int)
      Gen.(pair (oneof_list [ ("usd", 2); ("EUR", 2); ("jpy", 0); ("KRW", 0); ("kwd", 3); ("ugx", 2); ("zzz", 2) ]) (int_range 0 10_000_000))
      (fun ((currency, places), amount) ->
        let said = Waiting.Money.said ~currency amount in
        let digits = String.to_seq said |> Seq.filter (function '0' .. '9' -> true | _ -> false) |> String.of_seq in
        let after = Option.fold ~none:0 ~some:(fun at -> String.length said - at - 1) (String.index_opt said '.') in
        (int_of_string ("0u" ^ digits) = amount && after = places) || Test.fail_reportf "it says %s" said);
    Test.make ~name:"the clock refuses what is not RFC 3339" ~count:200 Pbt.utf8 (fun text ->
        match Waiting.Clock.of_rfc3339 text with None -> true | Some _ -> String.length text >= 20 && text.[4] = '-');
  ]

let () = Pbt.run tests
