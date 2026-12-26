open QCheck2

let () =
  let devices = Widgets.Host.hosted in
  let sources = [ "module Uses exposing (main)\n\nimport People\nimport Phone\n" ] in
  let passes manifest name =
    let reached = ref `Stopped in
    let handler =
      {
        Handler.perform =
          (fun _ _ () ->
            reached := `Passed;
            Lwt.return (Handler.Performed (Ok Value.V_unit, ())));
      }
    in
    ignore (Lwt_main.run ((Widgets.Manifest.ceiled manifest devices handler).Handler.perform (Value.Call { name; argument = V_unit }) [] ()));
    !reached = `Passed
  in
  let calls = [ "people.invite"; "people.revoke"; "phone.pair"; "phone.revoke"; "phone.wifi"; "listen.people.here"; "listen.people.agents"; "listen.people.invites"; "listen.people.secrets"; "listen.phone.paired" ] in
  let made =
    Gen.(
      map
        (fun ((people, devices), (listen, standing)) ->
          ( people,
            devices,
            standing,
            Result.get_ok
              (Apps.App.rights
                 ~modules:(match listen with `Listens -> [ ("listen", Handler.Ceiling.Reads) ] | `Deaf -> [])
                 ~calls:[] ~files:No_files ~commands:No_commands ~network:No_network ~people ~devices ~account:No_account) ))
        (pair
           (pair (oneof_list [ Apps.App.No_people; See_people; Invite_people ]) (oneof_list [ Apps.App.No_devices; See_devices; Pair_devices; Reach_devices ]))
           (pair (oneof_list [ `Listens; `Deaf ]) (oneof_list [ Widgets.Manifest.Granted; Withheld ]))))
  in
  Pbt.run
    [
      Test.make ~name:"TeaIDE hosts People and Phone as devices of its library" ~count:1 Gen.unit (fun () ->
          List.for_all
            (fun name -> List.exists (function Device.Hosted hosted -> hosted.name = name | _ -> false) devices)
            [ "Schemes"; "People"; "Phone"; "Cloud"; "Teaide" ]);
      Test.make
        ~name:"a widget invites, pairs or switches the Wi-Fi only when app.json's own section grants it and the person allowed the app; seeing never needs more"
        ~count:(Pbt.count 300) made (fun (people, devices_right, standing, rights) ->
          match Widgets.Manifest.within rights standing devices sources with
          | Error _ -> people = No_people || devices_right = No_devices
          | Ok manifest ->
              let granted = standing = Widgets.Manifest.Granted in
              List.for_all
                (fun call ->
                  let expected =
                    match call with
                    | "people.invite" | "people.revoke" | "listen.people.invites" | "listen.people.secrets" -> people = Invite_people && (granted || call = "listen.people.invites" || call = "listen.people.secrets")
                    | "phone.pair" | "phone.revoke" -> (devices_right = Pair_devices || devices_right = Reach_devices) && granted
                    | "phone.wifi" -> devices_right = Reach_devices && granted
                    | "listen.people.here" | "listen.people.agents" -> people <> No_people
                    | _ -> devices_right <> No_devices
                  in
                  match call with
                  | "listen.people.here" | "listen.people.agents" | "listen.people.invites" | "listen.people.secrets" | "listen.phone.paired" when List.mem_assoc "listen" rights.modules -> true
                  | _ -> passes manifest call = expected)
                calls
              && Widgets.Manifest.people manifest = (match (standing, people) with Withheld, Invite_people -> See_people | _, people -> people)
              && Widgets.Manifest.devices manifest = (match (standing, devices_right) with Withheld, (Pair_devices | Reach_devices) -> See_devices | _, devices -> devices));
      Test.make
        ~name:"a widget signs in, signs out, revokes or lists the account's devices only when app.json's account section grants it and the person allowed the app"
        ~count:(Pbt.count 100)
        Gen.(pair (oneof_list [ Apps.App.No_account; See_account; Sign_in_account ]) (oneof_list [ Widgets.Manifest.Granted; Withheld ]))
        (fun (account, standing) ->
          let rights =
            Result.get_ok
              (Apps.App.rights ~modules:[] ~calls:[] ~files:No_files ~commands:No_commands ~network:No_network ~people:No_people ~devices:No_devices ~account)
          in
          match Widgets.Manifest.within rights standing devices [ "module Uses exposing (main)\n\nimport Cloud\n" ] with
          | Error _ -> account = No_account
          | Ok manifest ->
              List.for_all
                (fun call ->
                  passes manifest call
                  =
                  match call with
                  | "listen.cloud.account" | "listen.cloud.devices" | "listen.cloud.waiting" | "listen.cloud.owner" | "listen.cloud.company" -> account <> No_account
                  | _ -> account = Sign_in_account && standing = Widgets.Manifest.Granted)
                [ "cloud.sign_in"; "cloud.sign_in_stop"; "cloud.sign_in_reopen"; "cloud.sign_out"; "cloud.revoke"; "cloud.company"; "listen.cloud.account"; "listen.cloud.devices"; "listen.cloud.waiting"; "listen.cloud.owner"; "listen.cloud.company" ]
              && Widgets.Manifest.account manifest = (match (standing, account) with Withheld, Sign_in_account -> See_account | _, account -> account));
      Test.make ~name:"a widget without an app.json never signs in, out or revokes, and sees no account" ~count:1 Gen.unit (fun () ->
          let manifest = Widgets.Manifest.declared devices [ "module Uses exposing (main)\n\nimport Cloud\n" ] in
          List.for_all (fun call -> not (passes manifest call)) [ "cloud.sign_in"; "cloud.sign_out"; "cloud.revoke"; "cloud.company" ]
          && Widgets.Manifest.account manifest = No_account);
      Test.make ~name:"a widget without an app.json never invites or pairs, and sees nobody" ~count:1 Gen.unit (fun () ->
          let manifest = Widgets.Manifest.declared devices sources in
          List.for_all (fun call -> not (passes manifest call)) [ "people.invite"; "people.revoke"; "phone.pair"; "phone.revoke"; "phone.wifi" ]
          && Widgets.Manifest.people manifest = No_people
          && Widgets.Manifest.devices manifest = No_devices);
      Test.make ~name:"app.json grants people and devices only through their own sections" ~count:(Pbt.count 50)
        Gen.(oneof_list [ `Module "people"; `Module "phone"; `Module "cloud"; `Module "people.x"; `Call "people.invite"; `Call "phone.pair"; `Call "cloud.sign_in" ])
        (fun named ->
          Result.is_error
            (match named with
            | `Module name -> Apps.App.rights ~modules:[ (name, Acts) ] ~calls:[] ~files:No_files ~commands:No_commands ~network:No_network ~people:No_people ~devices:No_devices ~account:No_account
            | `Call call -> Apps.App.rights ~modules:[] ~calls:[ call ] ~files:No_files ~commands:No_commands ~network:No_network ~people:No_people ~devices:No_devices ~account:No_account));
    ]
