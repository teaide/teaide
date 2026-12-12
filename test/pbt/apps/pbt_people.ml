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
  let calls = [ "people.invite"; "people.revoke"; "phone.pair"; "phone.revoke"; "listen.people.here"; "listen.people.invites"; "listen.phone.paired" ] in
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
                 ~calls:[] ~files:No_files ~commands:No_commands ~network:No_network ~people ~devices) ))
        (pair
           (pair (oneof_list [ Apps.App.No_people; See_people; Invite_people ]) (oneof_list [ Apps.App.No_devices; See_devices; Pair_devices ]))
           (pair (oneof_list [ `Listens; `Deaf ]) (oneof_list [ Widgets.Manifest.Granted; Withheld ]))))
  in
  Pbt.run
    [
      Test.make ~name:"TeaIDE hosts People and Phone as devices of its library" ~count:1 Gen.unit (fun () ->
          List.for_all
            (fun name -> List.exists (function Device.Hosted hosted -> hosted.name = name | _ -> false) devices)
            [ "Schemes"; "People"; "Phone"; "Teaide" ]);
      Test.make
        ~name:"a widget invites or pairs only when app.json's own section grants it and the person allowed the app; seeing never needs more"
        ~count:(Pbt.count 300) made (fun (people, devices_right, standing, rights) ->
          match Widgets.Manifest.within rights standing devices sources with
          | Error _ -> people = No_people || devices_right = No_devices
          | Ok manifest ->
              let granted = standing = Widgets.Manifest.Granted in
              List.for_all
                (fun call ->
                  let expected =
                    match call with
                    | "people.invite" | "people.revoke" | "listen.people.invites" -> people = Invite_people && (granted || call = "listen.people.invites")
                    | "phone.pair" | "phone.revoke" -> devices_right = Pair_devices && granted
                    | "listen.people.here" -> people <> No_people
                    | _ -> devices_right <> No_devices
                  in
                  match call with
                  | "listen.people.here" | "listen.people.invites" | "listen.phone.paired" when List.mem_assoc "listen" rights.modules -> true
                  | _ -> passes manifest call = expected)
                calls
              && Widgets.Manifest.people manifest = (match (standing, people) with Withheld, Invite_people -> See_people | _, people -> people)
              && Widgets.Manifest.devices manifest = (match (standing, devices_right) with Withheld, Pair_devices -> See_devices | _, devices -> devices));
      Test.make ~name:"a widget without an app.json never invites or pairs, and sees nobody" ~count:1 Gen.unit (fun () ->
          let manifest = Widgets.Manifest.declared devices sources in
          List.for_all (fun call -> not (passes manifest call)) [ "people.invite"; "people.revoke"; "phone.pair"; "phone.revoke" ]
          && Widgets.Manifest.people manifest = No_people
          && Widgets.Manifest.devices manifest = No_devices);
      Test.make ~name:"app.json grants people and devices only through their own sections" ~count:(Pbt.count 50)
        Gen.(oneof_list [ `Module "people"; `Module "phone"; `Module "people.x"; `Call "people.invite"; `Call "phone.pair" ])
        (fun named ->
          Result.is_error
            (match named with
            | `Module name -> Apps.App.rights ~modules:[ (name, Acts) ] ~calls:[] ~files:No_files ~commands:No_commands ~network:No_network ~people:No_people ~devices:No_devices
            | `Call call -> Apps.App.rights ~modules:[] ~calls:[ call ] ~files:No_files ~commands:No_commands ~network:No_network ~people:No_people ~devices:No_devices));
    ]
