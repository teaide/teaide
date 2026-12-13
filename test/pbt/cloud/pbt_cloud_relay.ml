open QCheck2
open Cloud_wire

let members =
  let account = Account.Id.fresh Cloud_seal.Entropy.octets in
  List.map
    (fun name ->
      let keys = Cloud_seal.Keys.generate () in
      ( keys,
        {
          Cloud_server.Member.account;
          device = { Device.id = Device.Id.fresh Cloud_seal.Entropy.octets; name = Option.get (Name.of_string name); sign = Cloud_seal.Keys.sign_key keys; box = Cloud_seal.Keys.box_key keys; kind = Some Computer };
        } ))
    [ "Mac"; "iPhone"; "iPad" ]

let member n = snd (List.nth members n)
let streams = List.init 4 (fun _ -> Stream.Id.fresh Cloud_seal.Entropy.octets)
let plenty = { Cloud_server.Limit.rate = 1e12; burst = 1e12 }
let origin = Option.get (Origin.of_string "http://127.0.0.1:4000")

let channels () =
  let opening, opener_hello = Cloud_seal.Channel.start () and answering, answerer_hello = Cloud_seal.Channel.start () in
  let (opener_keys, opener), (answerer_keys, answerer) = (List.nth members 0, List.nth members 1) in
  ( Result.get_ok (Cloud_seal.Channel.agree opener_keys opening Opener ~peer:answerer.device.box answerer_hello),
    Result.get_ok (Cloud_seal.Channel.agree answerer_keys answering Answerer ~peer:opener.device.box opener_hello) )

let message = Gen.string_size ~gen:Gen.char (Gen.int_range 0 200)

(** One thing that happens on [/link]. *)
type step =
  | Join of int  (** The [n]th device opens a link. *)
  | Serve of int  (** The [n]th link joined serves its core. *)
  | Open of int * int * int  (** Link, stream, device. *)
  | Frame of int * int * string  (** Link, stream, data. *)
  | Close of int * int
  | Leave of int
  | Revoke of int

let hub_routes =
  Test.make ~name:"the hub sends a frame only to the other end of its stream, never to a link that left, and drops every link of a revoked device"
    ~count:(Pbt.count 300)
    ~print:(fun steps ->
      String.concat "; "
        (List.map
           (function
             | Join d -> Printf.sprintf "join %d" d
             | Serve l -> Printf.sprintf "serve %d" l
             | Open (l, s, d) -> Printf.sprintf "%d opens s%d to %d" l s d
             | Frame (l, s, data) -> Printf.sprintf "%d frames s%d %S" l s data
             | Close (l, s) -> Printf.sprintf "%d closes s%d" l s
             | Leave l -> Printf.sprintf "%d leaves" l
             | Revoke d -> Printf.sprintf "revoke %d" d)
           steps))
    Gen.(
      list_size (int_range 1 40)
        (oneof_weighted
           [
             (3, map (fun d -> Join d) (int_range 0 2));
             (2, map (fun l -> Serve l) (int_range 0 5));
             (4, map3 (fun l s d -> Open (l, s, d)) (int_range 0 5) (int_range 0 3) (int_range 0 2));
             (6, map3 (fun l s data -> Frame (l, s, data)) (int_range 0 5) (int_range 0 3) message);
             (2, map2 (fun l s -> Close (l, s)) (int_range 0 5) (int_range 0 3));
             (1, map (fun l -> Leave l) (int_range 0 5));
             (1, map (fun d -> Revoke d) (int_range 0 2));
           ]))
    (fun steps ->
      let failed = ref [] in
      let expect label holds = match holds with true -> () | false -> failed := label :: !failed in
      let hub = ref (Cloud_server.Hub.empty plenty) and joined : (Cloud_server.Hub.link * int) list ref = ref [] and gone = ref [] in
      let link n = List.nth_opt (List.rev !joined) n in
      let device_of link = List.assoc link (List.map (fun (link, device) -> ((link : Cloud_server.Hub.link :> int), device)) !joined) in
      let streams_open = Hashtbl.create 4 in
      let perform (next, actions) = hub := next; actions in
      List.iter
        (fun step ->
          let actions =
            match step with
            | Join d ->
                let next, link, actions = Cloud_server.Hub.join !hub (member d) in
                hub := next;
                joined := (link, d) :: !joined;
                actions
            | Serve l -> Option.fold ~none:[] ~some:(fun (link, _) -> perform (Cloud_server.Hub.hear !hub ~now:0. link (Serve { origin; candidates = [] }))) (link l)
            | Open (l, s, d) ->
                Option.fold ~none:[]
                  ~some:(fun (link, _) ->
                    let actions = perform (Cloud_server.Hub.hear !hub ~now:0. link (Open { stream = List.nth streams s; peer = (member d).device.id })) in
                    List.iter
                      (function
                        | Cloud_server.Hub.Send { link = answerer; message = Opened { stream; _ } } when Stream.Id.equal stream (List.nth streams s) ->
                            Hashtbl.replace streams_open s ((link : Cloud_server.Hub.link :> int), (answerer : Cloud_server.Hub.link :> int))
                        | Send _ | Drop _ -> ())
                      actions;
                    actions)
                  (link l)
            | Frame (l, s, data) ->
                Option.fold ~none:[]
                  ~some:(fun (link, _) ->
                    let actions = perform (Cloud_server.Hub.hear !hub ~now:0. link (Frame { stream = List.nth streams s; data })) in
                    let framed = List.filter_map (function Cloud_server.Hub.Send { link; message = Frame { data = sent; _ } } -> Some ((link : Cloud_server.Hub.link :> int), sent) | Send _ | Drop _ -> None) actions in
                    let link = (link : Cloud_server.Hub.link :> int) in
                    (match Hashtbl.find_opt streams_open s with
                    | Some (opener, answerer) when opener = link -> expect "a frame reaches the answerer, unchanged" (framed = [ (answerer, data) ])
                    | Some (opener, answerer) when answerer = link -> expect "a frame reaches the opener, unchanged" (framed = [ (opener, data) ])
                    | Some _ | None -> expect "a frame on a stream the link is not an end of goes nowhere" (framed = []));
                    actions)
                  (link l)
            | Close (l, s) ->
                Option.fold ~none:[]
                  ~some:(fun (link, _) ->
                    let actions = perform (Cloud_server.Hub.hear !hub ~now:0. link (Close { stream = List.nth streams s })) in
                    Option.iter
                      (fun (opener, answerer) -> match opener = (link : Cloud_server.Hub.link :> int) || answerer = (link : Cloud_server.Hub.link :> int) with true -> Hashtbl.remove streams_open s | false -> ())
                      (Hashtbl.find_opt streams_open s);
                    actions)
                  (link l)
            | Leave l ->
                Option.fold ~none:[]
                  ~some:(fun (link, _) ->
                    gone := (link : Cloud_server.Hub.link :> int) :: !gone;
                    perform (Cloud_server.Hub.leave !hub link))
                  (link l)
            | Revoke d ->
                let actions = perform (Cloud_server.Hub.revoked !hub (member d).device.id) in
                let dropped = List.filter_map (function Cloud_server.Hub.Drop link -> Some (link : Cloud_server.Hub.link :> int) | Send _ -> None) actions in
                let live = List.filter_map (fun (link, device) -> match (device = d, List.mem (link : Cloud_server.Hub.link :> int) !gone) with true, false -> Some (link : Cloud_server.Hub.link :> int) | _ -> None) !joined in
                expect "every live link of a revoked device is dropped" (List.sort compare dropped = List.sort compare live);
                gone := dropped @ !gone;
                actions
          in
          let streams_gone = Hashtbl.fold (fun s (opener, answerer) gone_streams -> match List.mem opener !gone || List.mem answerer !gone with true -> s :: gone_streams | false -> gone_streams) streams_open [] in
          List.iter (Hashtbl.remove streams_open) streams_gone;
          List.iter
            (function
              | Cloud_server.Hub.Send { link; message } ->
                  expect "nothing is sent to a link that left" (not (List.mem (link : Cloud_server.Hub.link :> int) !gone));
                  Option.iter
                    (fun peers ->
                      expect "a presence never lists the receiver's own device"
                        (List.for_all (fun (peer : Peer.t) -> not (Device.Id.equal peer.device.id (member (device_of (link : Cloud_server.Hub.link :> int))).device.id)) peers))
                    (match message with Presence peers -> Some peers | Opened _ | Frame _ | Closed _ | Refused _ | Taken -> None)
              | Drop _ -> ())
            actions)
        steps;
      match !failed with [] -> true | failed -> Test.fail_reportf "%s" (String.concat "; " (List.sort_uniq compare failed)))

let round_trip =
  Test.make ~name:"what one end seals the other unseals, in order, both ways" ~count:(Pbt.count 50)
    Gen.(list_size (int_range 1 20) (pair (oneof_list [ `Out; `Back ]) message))
    (fun talk ->
      let opener, answerer = channels () in
      Result.is_ok
        (List.fold_left
           (fun state (way, text) ->
             Result.bind state (fun (opener, answerer) ->
                 let from, into = match way with `Out -> (opener, answerer) | `Back -> (answerer, opener) in
                 Result.bind (Cloud_seal.Channel.seal from text) (fun (from, sealed) ->
                     Result.bind (Cloud_seal.Channel.unseal into sealed) (fun (into, opened) ->
                         match (String.equal opened text, way) with
                         | false, _ -> Error (`Seal Cloud_seal.Channel.Forged)
                         | true, `Out -> Ok (from, into)
                         | true, `Back -> Ok (into, from)))))
           (Ok (opener, answerer)) talk))

let tamper =
  Test.make ~name:"a changed, replayed, reordered or foreign frame never opens" ~count:(Pbt.count 100)
    Gen.(triple message message (pair nat (int_range 1 255)))
    (fun (first, second, (at, flip)) ->
      let forged label = function
        | Error (`Seal Cloud_seal.Channel.Forged) -> true
        | Ok _ | Error (`Seal (Cloud_seal.Channel.Bad_point | Exhausted)) -> Test.fail_reportf "%s was opened" label
      in
      let opener, answerer = channels () in
      let opener, sealed_first = Result.get_ok (Cloud_seal.Channel.seal opener first) in
      let _, sealed_second = Result.get_ok (Cloud_seal.Channel.seal opener second) in
      let changed = String.mapi (fun index c -> match index = at mod String.length sealed_first with true -> Char.chr (Char.code c lxor flip) | false -> c) sealed_first in
      let after_first = fst (Result.get_ok (Cloud_seal.Channel.unseal answerer sealed_first)) in
      forged "a changed frame" (Cloud_seal.Channel.unseal answerer changed)
      && forged "a frame out of order" (Cloud_seal.Channel.unseal answerer sealed_second)
      && forged "a replayed frame" (Cloud_seal.Channel.unseal after_first sealed_first)
      && forged "a frame of another stream" (Cloud_seal.Channel.unseal (snd (channels ())) sealed_first))

let blind =
  Test.make ~name:"the relay carries only sealed frames: no plaintext of 8 octets or more ever passes through the hub" ~count:(Pbt.count 50)
    Gen.(list_size (int_range 1 10) (string_size ~gen:char (int_range 8 200)))
    (fun texts ->
      let hub = Cloud_server.Hub.empty plenty in
      let hub, serving, _ = Cloud_server.Hub.join hub (member 0) in
      let hub, dialing, _ = Cloud_server.Hub.join hub (member 1) in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = [] }) in
      let stream = List.hd streams in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. dialing (Open { stream; peer = (member 0).device.id }) in
      let opener, _ = channels () in
      let _, _, carried =
        List.fold_left
          (fun (hub, opener, carried) text ->
            let opener, sealed = Result.get_ok (Cloud_seal.Channel.seal opener text) in
            let hub, actions = Cloud_server.Hub.hear hub ~now:0. dialing (Frame { stream; data = sealed }) in
            (hub, opener, List.filter_map (function Cloud_server.Hub.Send { message = Frame { data; _ }; _ } -> Some data | Send _ | Drop _ -> None) actions @ carried))
          (hub, opener, []) texts
      in
      let rec holds text data at = at + String.length text <= String.length data && (String.equal (String.sub data at (String.length text)) text || holds text data (at + 1)) in
      List.length carried = List.length texts && List.for_all (fun text -> List.for_all (fun data -> not (holds text data 0)) carried) texts)

let throttled =
  Test.make ~name:"an account's relay never carries more than its burst plus its rate over the time that passed" ~count:(Pbt.count 100)
    Gen.(list_size (int_range 1 60) (pair (int_range 0 400) (int_range 0 2000)))
    (fun frames ->
      let budget = { Cloud_server.Limit.rate = 4096.; burst = 16384. } in
      let hub = Cloud_server.Hub.empty budget in
      let hub, serving, _ = Cloud_server.Hub.join hub (member 0) in
      let hub, dialing, _ = Cloud_server.Hub.join hub (member 1) in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. serving (Serve { origin; candidates = [] }) in
      let stream = List.hd streams in
      let hub, _ = Cloud_server.Hub.hear hub ~now:0. dialing (Open { stream; peer = (member 0).device.id }) in
      let _, now, carried =
        List.fold_left
          (fun (hub, now, carried) (wait, size) ->
            let now = now +. (float_of_int wait /. 1000.) in
            let hub, _ = Cloud_server.Hub.hear hub ~now dialing (Open { stream; peer = (member 0).device.id }) in
            let hub, actions = Cloud_server.Hub.hear hub ~now dialing (Frame { stream; data = String.make size 'x' }) in
            let sent = List.fold_left (fun sum -> function Cloud_server.Hub.Send { message = Frame { data; _ }; _ } -> sum +. 256. +. float_of_int (String.length data) | Send _ | Drop _ -> sum) 0. actions in
            (hub, now, carried +. sent))
          (hub, 0., 0.) frames
      in
      carried <= budget.burst +. (budget.rate *. now) +. 1.)

let () = Pbt.run [ hub_routes; round_trip; tamper; blind; throttled ]
