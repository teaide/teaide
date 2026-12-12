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
    let server = Dream.serve ~interface:"127.0.0.1" ~port ~stop (Cloud_server.Service.handler store { rate = 1048576.; burst = 1048576. }) in
    let origin = Option.get (Cloud_wire.Origin.of_string (Printf.sprintf "http://127.0.0.1:%d" port)) in
    Lwt_main.run
      (let open Lwt.Syntax in
       let* () = Lwt_unix.sleep 0.05 in
       let* held = run origin in
       Lwt.wakeup_later stopping ();
       let+ () = server in
       held)
  in
  let account origin device = Cloud.Account.create ~config:(folder ()) ~server:(Some origin) ~device:(named device) ~changed:ignore in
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
              let own = Cloud_wire.Device.Id.to_string (Result.get_ok signed).device.id in
              let* enrolled =
                Lwt_list.map_s
                  (fun index ->
                    Lwt.map
                      (fun made -> Cloud_wire.Device.Id.to_string (Result.get_ok made : Cloud.Credentials.t).device.id)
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
      Test.make ~name:"another name is refused as one_account_only; the same name signs in" ~count:(Pbt.count 4)
        Gen.(pair (oneof_list [ "Gleb"; "Anna" ]) (oneof_list [ "Gleb"; "Anna" ]))
        (fun (first, second) ->
          served (fun origin ->
              let open Lwt.Syntax in
              let* _ = Cloud.Account.sign_in (account origin "Mac") (named first) in
              let+ again = Cloud.Account.sign_in (account origin "iPad") (named second) in
              match (again, first = second) with
              | Ok _, true -> true
              | Error (`Client (Cloud.Client.Refused Cloud_wire.Problem.One_account_only)), false -> true
              | Ok _, false | Error _, (true | false) -> false));
      Test.make ~name:"signing out forgets the sign-in and takes this computer off the account" ~count:1 Gen.unit (fun () ->
          served (fun origin ->
              let open Lwt.Syntax in
              let config = folder () in
              let mac = Cloud.Account.create ~config ~server:(Some origin) ~device:(named "Mac") ~changed:ignore in
              let* _ = Cloud.Account.sign_in mac (named "Gleb") in
              let* out = Cloud.Account.sign_out mac in
              let phone = account origin "iPhone" in
              let+ _ = Cloud.Account.sign_in phone (named "Gleb") in
              Result.is_ok out
              && (match Cloud.Account.standing mac with Signed_out _ -> true | Unconfigured | Signed_in _ -> false)
              && (match Cloud.Account.standing (Cloud.Account.create ~config ~server:None ~device:(named "Mac") ~changed:ignore) with
                 | Unconfigured -> true
                 | Signed_out _ | Signed_in _ -> false)
              && List.length (ids phone) = 1));
    ]
