open QCheck2

let () =
  let free_port () =
    let socket = Unix.socket PF_INET SOCK_STREAM 0 in
    Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
    let port = match Unix.getsockname socket with ADDR_INET (_, port) -> port | ADDR_UNIX _ -> 0 in
    Unix.close socket;
    port
  in
  let named text = Option.get (Cloud_wire.Name.of_string text) in
  let folder () =
    let path = Filename.temp_file "teaide-cloud-account" "" in
    Sys.remove path;
    Sys.mkdir path 0o700;
    path
  in
  let served run =
    let port = free_port () in
    let store = Result.get_ok (Cloud_server.Store.open_ (Filename.temp_file "teaide-cloud-account" ".sqlite")) in
    let stop, stopping = Lwt.wait () in
    let config = Cloud_server.Config.bare ~base:(Printf.sprintf "http://127.0.0.1:%d" port) ~local:Local_offered in
    let server = Dream.serve ~interface:"127.0.0.1" ~port ~stop (Cloud_server.Service.handler store config { Cloud_server.Service.launch with relay = { rate = 1048576.; burst = 1048576. } } ~idle:60.) in
    let origin = Option.get (Cloud_wire.Origin.of_string (Printf.sprintf "http://127.0.0.1:%d" port)) in
    Lwt_main.run
      (let open Lwt.Syntax in
       let* () = Lwt_unix.sleep 0.05 in
       let* held = run origin in
       Lwt.wakeup_later stopping ();
       let+ () = server in
       held)
  in
  let account origin device = Cloud.Account.create ~config:(folder ()) ~server:(Some origin) ~device:(named device) ~browse:(fun _ -> Lwt.return_unit) ~every:0.1 ~changed:ignore in
  let ids account = List.map (fun (device : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.to_string device.id) (Cloud.Account.devices account) in
  Pbt.run
    [
      Test.make ~name:"a revoked device leaves the account's list; this computer stays on it" ~count:(Pbt.count 4)
        Gen.(pair (int_range 1 3) (int_range 0 2))
        (fun (phones, nth) ->
          served (fun origin ->
              let open Lwt.Syntax in
              let mac = account origin "Mac" in
              let* signed = Cloud.Account.sign_in mac (named "Gleb") in
              let own = Cloud_wire.Device.Id.to_string (Result.get_ok signed).credentials.device.id in
              let* enrolled =
                Lwt_list.map_s
                  (fun index ->
                    Lwt.map
                      (fun made -> Cloud_wire.Device.Id.to_string (Result.get_ok made : Cloud.Client.login).credentials.device.id)
                      (Cloud.Client.login ~config:(folder ()) ~server:origin ~name:(named "Gleb") ~device:(named (Printf.sprintf "Phone %d" index))))
                  (List.init phones Fun.id)
              in
              let gone = List.nth enrolled (nth mod phones) in
              let* revoked = Cloud.Account.revoke mac gone in
              Lwt.return
                (Result.is_ok revoked
                && (not (List.mem gone (ids mac)))
                && List.mem own (ids mac)
                && List.for_all (fun kept -> kept = gone || List.mem kept (ids mac)) enrolled)));
      Test.make ~name:"another name signs in to an account of its own; the same name to the same account" ~count:(Pbt.count 4)
        Gen.(pair (oneof_list [ "Gleb"; "Anna" ]) (oneof_list [ "Gleb"; "Anna" ]))
        (fun (first, second) ->
          served (fun origin ->
              let open Lwt.Syntax in
              let* one = Cloud.Account.sign_in (account origin "Mac") (named first) in
              let+ again = Cloud.Account.sign_in (account origin "iPad") (named second) in
              match (one, again) with
              | Ok one, Ok again -> Cloud_wire.Account.Id.equal one.credentials.account.id again.credentials.account.id = (first = second)
              | _ -> false));
      Test.make ~name:"signing in again with fresh keys under a taken name enrols beside the device that has it, which stays listed"
        ~count:(Pbt.count 4) Gen.(int_range 1 3)
        (fun again ->
          served (fun origin ->
              let open Lwt.Syntax in
              let* first = Cloud.Client.login ~config:(folder ()) ~server:origin ~name:(named "Gleb") ~device:(named "gleb-mac") in
              let old = (Result.get_ok first).credentials.device in
              let* later = Lwt_list.map_s (fun _ -> Cloud.Client.login ~config:(folder ()) ~server:origin ~name:(named "Gleb") ~device:(named "gleb-mac")) (List.init again Fun.id) in
              let fresh = Cloud.Account.create ~config:(folder ()) ~server:(Some origin) ~device:(named "gleb-mac") ~browse:(fun _ -> Lwt.return_unit) ~every:0.1 ~changed:ignore in
              let+ signed = Cloud.Account.sign_in fresh (named "Gleb") in
              let names = List.map (fun (device : Cloud_wire.Device.t) -> Cloud_wire.Name.to_string device.name) (Cloud.Account.devices fresh) in
              List.for_all
                (function
                  | Ok ({ naming = Beside held; _ } : Cloud.Client.login) -> Cloud_wire.Device.Id.equal held.id old.id
                  | Ok { naming = As_asked; _ } | Error _ -> false)
                (later @ [ signed ])
              && List.sort_uniq compare names = List.sort compare names
              && List.length names = again + 2
              && List.mem "gleb-mac" names
              && List.mem (Printf.sprintf "gleb-mac %d" (again + 1)) names));
      Test.make ~name:"a sign-in writes its credentials where the config folder and its parents do not exist yet"
        ~count:(Pbt.count 4) ~print:Print.int Gen.(int_range 1 4)
        (fun depth ->
          served (fun origin ->
              let open Lwt.Syntax in
              let config = List.fold_left Filename.concat (folder ()) (List.init depth (Printf.sprintf "missing-%d")) in
              let+ login = Cloud.Client.login ~config ~server:origin ~name:(named "Gleb") ~device:(named "fresh-mac") in
              match (login, Cloud.Credentials.read ~config) with
              | Ok _, Ok (Signed_in _) -> true
              | Ok _, (Ok Signed_out | Error _) | Error _, _ -> false));
      Test.make ~name:"any number of sign-ins from one core, at once or one after another, leave exactly one device for its key"
        ~count:(Pbt.count 6) ~print:Print.(pair int int) Gen.(pair (int_range 1 6) (int_range 0 3))
        (fun (together, after) ->
          served (fun origin ->
              let open Lwt.Syntax in
              let config = folder () in
              let mac = Cloud.Account.create ~config ~server:(Some origin) ~device:(named "gleb-mac") ~browse:(fun _ -> Lwt.return_unit) ~every:0.1 ~changed:ignore in
              let* _ = Cloud.Client.login ~config:(folder ()) ~server:origin ~name:(named "Gleb") ~device:(named "iPhone") in
              let* at_once = Lwt_list.map_p (fun _ -> Cloud.Account.sign_in mac (named "Gleb")) (List.init together Fun.id) in
              let+ one_by_one = Lwt_list.map_s (fun _ -> Cloud.Account.sign_in mac (named "Gleb")) (List.init after Fun.id) in
              let signed = List.filter_map Result.to_option (at_once @ one_by_one) in
              let own = match Cloud.Credentials.read ~config with Ok (Signed_in credentials) -> Some credentials | Ok Signed_out | Error _ -> None in
              let keyed =
                List.filter
                  (fun (device : Cloud_wire.Device.t) ->
                    Option.fold ~none:false
                      ~some:(fun (credentials : Cloud.Credentials.t) ->
                        String.equal (Cloud_wire.Public_key.Sign.to_octets device.sign) (Cloud_wire.Public_key.Sign.to_octets (Cloud_seal.Keys.sign_key credentials.keys)))
                      own)
                  (Cloud.Account.devices mac)
              in
              List.length signed = together + after
              && List.length (Cloud.Account.devices mac) = 2
              && List.length keyed = 1
              && List.for_all
                   (fun ({ credentials; naming } : Cloud.Client.login) ->
                     naming = As_asked && Cloud_wire.Name.to_string credentials.device.name = "gleb-mac"
                     && List.for_all (fun (device : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.equal device.id credentials.device.id) keyed)
                   signed));
      Test.make ~name:"signing out forgets the sign-in, takes this computer off the account and offers the ways to sign in at once" ~count:1 Gen.unit (fun () ->
          served (fun origin ->
              let open Lwt.Syntax in
              let config = folder () in
              let mac = Cloud.Account.create ~config ~server:(Some origin) ~device:(named "Mac") ~browse:(fun _ -> Lwt.return_unit) ~every:0.1 ~changed:ignore in
              let* _ = Cloud.Account.sign_in mac (named "Gleb") in
              let* out = Cloud.Account.sign_out mac in
              let* () = Lwt_unix.sleep 0.5 in
              let phone = account origin "iPhone" in
              let+ _ = Cloud.Account.sign_in phone (named "Gleb") in
              Result.is_ok out
              && Option.is_some (Cloud.Account.offer mac)
              && (match Cloud.Account.standing mac with Signed_out _ -> true | Unconfigured | Signed_in _ -> false)
              && (match Cloud.Account.standing (Cloud.Account.create ~config ~server:None ~device:(named "Mac") ~browse:(fun _ -> Lwt.return_unit) ~every:0.1 ~changed:ignore) with
                 | Unconfigured -> true
                 | Signed_out _ | Signed_in _ -> false)
              && List.length (ids phone) = 1));
      Test.make ~name:"taken off the account from another device, while it serves its core or before it starts, this computer signs itself out and names no Mac for an invite"
        ~count:(Pbt.count 4) ~print:(function `Serving -> "serving" | `Started_later -> "started later")
        Gen.(oneof_list [ `Serving; `Started_later ])
        (fun order ->
          served (fun origin ->
              let open Lwt.Syntax in
              let mac = account origin "Mac" and phone = account origin "iPhone" in
              let serve () =
                Cloud.Account.serve mac ~core:origin
                  ~phones:
                    (Host
                       {
                         asked = (fun ~name:_ -> Error Name);
                         codes = (fun () -> []);
                         missed = (fun () -> Code);
                         pair = (fun ~code:_ ~name:_ ~peer:_ -> Error Code);
                         proven = (fun _ -> None);
                         serve = (fun () _ -> Lwt.return_unit);
                         invited = (fun _ -> None);
                         passed = (fun _ -> Lwt.return_error Cloud.Phone.Company);
                         version = "test";
                         origin = "https://app.test";
                       })
                  ~doors:(fun () -> [])
                  ~say:ignore
              in
              let named_mac () = Option.map (fun (device : Cloud_wire.Device.t) -> Cloud_wire.Device.Id.to_string device.id) (Cloud.Account.here mac) in
              let* _ = Cloud.Account.sign_in mac (named "Gleb") in
              let* _ = Cloud.Account.sign_in phone (named "Gleb") in
              let own = List.hd (ids mac) in
              let* before =
                match order with
                | `Serving ->
                    serve ();
                    let+ () = Lwt_unix.sleep 0.3 in
                    named_mac () = Some own
                | `Started_later -> Lwt.return true
              in
              let* revoked = Cloud.Account.revoke phone own in
              (match order with `Serving -> () | `Started_later -> serve ());
              let rec out tries =
                match (Cloud.Account.standing mac, tries) with
                | Signed_out _, _ -> Lwt.return true
                | (Signed_in _ | Unconfigured), 0 -> Lwt.return false
                | (Signed_in _ | Unconfigured), _ ->
                    let* () = Lwt_unix.sleep 0.05 in
                    out (tries - 1)
              in
              let+ out = out 100 in
              before && Result.is_ok revoked && out && named_mac () = None && ids mac = []));
    ]
