open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (reached, shown)";
      "";
      "import Object exposing (Audience(..), Object(..), Viewer(..))";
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
      "        Just (MachineObject id) ->";
      "            \"machine \" ++ id";
      "";
      "        Just (TerminalObject id) ->";
      "            \"terminal \" ++ id";
      "        Just (StoreObject id) ->";
      "            \"store \" ++ id";
      "";
      "        Just (CoreObject whole) ->";
      "            \"core \" ++ whole";
      "";
      "        Nothing ->";
      "            \"nothing\"";
      "";
      "";
      "reached : String -> String";
      "reached spec =";
      "    case String.split \"|\" spec of";
      "        [ seat, person, audience, uri ] ->";
      "            let";
      "                viewer =";
      "                    if seat == \"guest\" then";
      "                        GuestOf person";
      "";
      "                    else";
      "                        MemberOf person";
      "";
      "                told =";
      "                    if audience == \"everyone\" then";
      "                        ForEveryone";
      "";
      "                    else if audience == \"unsaid\" then";
      "                        Unsaid";
      "";
      "                    else";
      "                        OnlyFor audience";
      "            in";
      "            String.join \",\" (List.map (\\object -> case object of";
      "                FileObject id -> id";
      "                _ -> \"other\") (Object.reaching viewer told [ uri ]))";
      "";
      "        _ ->";
      "            \"bad\"";
      "";
    ]

let program, shown, reached =
  let entry name = { Value.module_name = "Harness"; name } in
  match Lang.compile_modules Lang.Calls.pure [ ("Object", source); ("Harness", harness) ] ~entries:[ entry "shown"; entry "reached" ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match (Interp.lookup program (entry "shown"), Interp.lookup program (entry "reached")) with
      | Ok (V_closure shown), Ok (V_closure reached) -> (program, shown, reached)
      | _ -> failwith "Harness.shown or Harness.reached is not a function")

let read uri = Result.map Wire.json (Interp.apply program shown (V_string uri))

(** A shell open somewhere: whose it is, and whether it is a guest's. *)
type shell = { person : string; seat : [ `Guest | `Member ] }

(** Words said to open a file: by whom, the verb, the file, whether they point at it ("it") after it was named, and
    the words that share it, if any. *)
type said = { speaker : string; verb : string; file : string; pointing : [ `Named | `Pointed ]; sharing : string option }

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
            | Machine -> "machine " ^ id
            | Store_app -> "store " ^ id
            | Terminal -> "terminal " ^ id
            | Thread -> "thread " ^ id
            | Layout | Layer | Pack | Session | Agent | Comment | Integration | Setting | Evidence | Budget -> "core " ^ uri
          in
          match read uri with
          | Ok (`String said) -> said = wanted || Test.fail_reportf "%S read as %S" uri said
          | Ok other -> Test.fail_reportf "%S read as %s" uri (Yojson.Safe.to_string other)
          | Error _ -> Test.fail_reportf "%S did not run" uri);
      Test.make ~name:"open-by-words reaches exactly the speaker's shells unless they share it" ~count:(Pbt.count 300)
        ~print:(fun (shells, said) ->
          Printf.sprintf "%s said %S %S %s %s; shells %s" said.speaker said.verb said.file
            (match said.pointing with `Named -> "named" | `Pointed -> "pointed")
            (Option.value ~default:"unshared" said.sharing)
            (String.concat ", " (List.map (fun shell -> shell.person ^ match shell.seat with `Guest -> " (guest)" | `Member -> "") shells)))
        (let people = [ "ravi-patel"; "maya-chen"; "sam-okafor"; "mira-sato" ] in
         Gen.(
          pair
            (list_size (int_range 1 6) (map2 (fun person seat -> { person; seat }) (oneof_list people) (oneof_list [ `Guest; `Member ])))
            (map
               (fun (speaker, verb, file, (pointing, sharing)) -> { speaker; verb; file; pointing; sharing })
               (quad (oneof_list people) (oneof_list [ "open"; "show"; "открой"; "покажи" ]) (oneof_list [ "NOTES.md"; "src/main.ml"; "docs/self.md" ])
                  (pair (oneof_list [ `Named; `Pointed ]) (option (oneof_list [ "for everyone"; "to everyone"; "with everybody"; "всем"; "для всех" ])))))))
        (fun (shells, said) ->
          let uri = Self.Ref.to_uri (Option.get (Self.Ref.make File said.file)) in
          let goal = Protocol.Goal_id "g1" in
          let named =
            Protocol.Goal_arranged { goal; ops = [ Open_object { ref = uri } ]; said = ""; before = `Null; audience = None }
          in
          let map =
            Self.Catalogue.of_live
              (List.mapi (fun at body -> { Protocol.seq = at + 1; ts = float_of_int at; session = Protocol.Session_id "s"; body }) (match said.pointing with `Named -> [] | `Pointed -> [ named ]))
              { Self.Catalogue.unseen with files = [ said.file ] }
          in
          let words =
            String.concat " "
              (List.filter (fun word -> word <> "")
                 [ said.verb; (match (said.pointing, said.sharing) with `Named, _ -> said.file | `Pointed, Some _ -> "" | `Pointed, None -> "it"); Option.value ~default:"" said.sharing ])
          in
          match Self.Summoning.read map ~within:(Some goal) words with
          | Some (Summoned { ops; reach; _ }) ->
              let audience = Self.Summoning.audience reach (Some { person = said.speaker; name = said.speaker }) in
              let told = match audience with Some (To_speaker { by }) -> by.person | Some (To_everyone _) -> "everyone" | None -> "unsaid" in
              let opened =
                List.filter
                  (fun shell ->
                    List.exists
                      (fun (op : Protocol.arrangement_op) ->
                        match op with
                        | Open_object { ref } -> (
                            match
                              Interp.apply program reached
                                (V_string (String.concat "|" [ (match shell.seat with `Guest -> "guest" | `Member -> "member"); shell.person; told; ref ]))
                            with
                            | Ok value -> Wire.json value = `String said.file
                            | Error _ -> false)
                        | _ -> false)
                      ops)
                  shells
              in
              let wanted = match said.sharing with Some _ -> shells | None -> List.filter (fun shell -> shell.person = said.speaker) shells in
              opened = wanted
              || Test.fail_reportf "%S (audience %s) opened in %s, wanted %s" words told
                   (String.concat ", " (List.map (fun shell -> shell.person) opened))
                   (String.concat ", " (List.map (fun shell -> shell.person) wanted))
          | Some (Asked _ | Connecting _ | Defining _ | Toolchain _) | None -> Test.fail_reportf "%S did not read as one thing to open" words);
      Test.make ~name:"words that are not a ref URI are nothing to the shell" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          assume (not (String.starts_with ~prefix:"teaide:" text));
          read text = Ok (`String "nothing"));
    ]
