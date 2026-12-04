open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (shown)";
      "";
      "import Object exposing (Object(..))";
      "";
      "";
      "shown : String -> String";
      "shown uri =";
      "    case Object.parse uri of";
      "        Just (FileObject id) ->";
      "            \"file \" ++ id";
      "";
      "        Just (DiffObject id) ->";
      "            \"diff \" ++ id";
      "";
      "        Just (ThreadObject id) ->";
      "            \"thread \" ++ id";
      "";
      "        Just (PersonObject id) ->";
      "            \"person \" ++ id";
      "";
      "        Just (CommandObject id) ->";
      "            \"command \" ++ id";
      "";
      "        Just (ViewObject id) ->";
      "            \"view \" ++ id";
      "";
      "        Just (WidgetObject id) ->";
      "            \"widget \" ++ id";
      "";
      "        Just (CoreObject whole) ->";
      "            \"core \" ++ whole";
      "";
      "        Nothing ->";
      "            \"nothing\"";
      "";
    ]

let program, shown =
  let entry = { Value.module_name = "Harness"; name = "shown" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Object", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match Interp.lookup program entry with Ok (V_closure shown) -> (program, shown) | _ -> failwith "Harness.shown is not a function")

let read uri = Result.map Wire.json (Interp.apply program shown (V_string uri))

let () =
  Pbt.run
    [
      Test.make ~name:"the shell reads every ref URI the core writes back to its kind and its id" ~count:(Pbt.count 1000)
        ~print:(fun (kind, id) -> Self.Ref.to_uri (Option.get (Self.Ref.make kind id)))
        Gen.(pair (oneof_list Self.Ref.kinds) (oneof [ Pbt.utf8; oneof_list [ "src/main.ml"; "a b"; "%"; "x#y?z"; "Мира"; "teaide:file/x" ] ]))
        (fun (kind, id) ->
          assume (id <> "");
          let uri = Self.Ref.to_uri (Option.get (Self.Ref.make kind id)) in
          let wanted =
            match kind with
            | File -> "file " ^ id
            | Diff -> "diff " ^ id
            | Person -> "person " ^ id
            | Command -> "command " ^ id
            | View -> "view " ^ id
            | Widget -> "widget " ^ id
            | Layout | Layer | Pack | Session | Agent | Comment | Integration | Setting | Evidence -> "core " ^ uri
          in
          match read uri with
          | Ok (`String said) -> said = wanted || Test.fail_reportf "%S read as %S" uri said
          | Ok other -> Test.fail_reportf "%S read as %s" uri (Yojson.Safe.to_string other)
          | Error _ -> Test.fail_reportf "%S did not run" uri);
      Test.make ~name:"words that are not a ref URI are nothing to the shell" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          assume (not (String.starts_with ~prefix:"teaide:" text));
          read text = Ok (`String "nothing"));
    ]
