type t = Handler.Ceiling.grant list

let declared devices sources =
  let imported =
    List.concat_map
      (fun source ->
        List.filter_map
          (fun line -> match String.split_on_char ' ' (String.trim line) with "import" :: module_name :: _ -> Some module_name | _ -> None)
          (String.split_on_char '\n' source))
      sources
  in
  Handler.Ceiling.Module { name = "listen"; access = Reads }
  :: List.concat_map
       (function
         | Device.Hosted hosted when List.mem hosted.name imported -> List.map (fun (call, _) -> Handler.Ceiling.Call call) hosted.calls
         | Device.Api api when List.mem (Api.name api) imported -> [ Handler.Ceiling.Module { name = "api." ^ Api.name api; access = Acts } ]
         | Device.Hosted _ | Api _ | Fetch | Model | Held_model | Person | Held_person | Held_fetch | Catalog -> [])
       devices

let ceiled t devices handler = Handler.ceiled t ~class_of:(Handler.class_of devices) handler
