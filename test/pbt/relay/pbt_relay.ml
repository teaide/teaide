open QCheck2

let window = "/w/.git"
let others = [ "/p/.git"; "/q/.git" ]
let unknown = "/gone/.git"
let port project = 4000 + Hashtbl.hash project mod 1000

let core project =
  Option.get (Projects.Core.of_daemon (`Assoc [ ("project", `Assoc [ ("port", `Int (port project)); ("token", `String ("t" ^ project)) ]) ]))


let command =
  Gen.(
    oneof
      [
        map (fun n -> Protocol.Goal_stop { goal = Goal_id (Printf.sprintf "g%d" n) }) (int_range 1 9);
        map (fun n -> Protocol.Question_stop { question = Question_id (Printf.sprintf "q%d" n); keep = None }) (int_range 1 9);
        map (fun text -> Protocol.Chat_say { text; session = None; delivery = None; attachments = None; addressed = None; groom_with = None }) Pbt.utf8;
        map (fun runs -> Protocol.Trust_grant { runs }) (list_size (int_range 0 2) Pbt.utf8);
        map (fun n -> Protocol.Widget_drop { widget = Widget_id (Printf.sprintf "w%d" n) }) (int_range 1 9);
        map (fun seq -> Protocol.Log_since { seq }) (int_range 0 9);
        map (fun after -> Protocol.Browser_look { after }) (int_range 0 9);
        map (fun url -> Protocol.Browser_open { url }) Pbt.utf8;
      ])

let scene = Gen.(pair (list_size (int_range 0 12) (pair (oneof_list (window :: unknown :: others)) command)) (list_size (int_range 0 4) (pair (oneof_list others) Pbt.utf8)))

let routed =
  Test.make ~name:"a chat command reaches the core of its chat's project and no other, a command that is not a chat's is refused, and a core's greeting never reaches the page"
    ~count:(Pbt.count 300)
    ~print:(fun (sent, _) -> String.concat "; " (List.map (fun (project, command) -> project ^ " " ^ Yojson.Safe.to_string (Protocol.command_to_json command)) sent))
    scene
    (fun (sent, sources) ->
      let posted = Hashtbl.create 4 and here = ref [] and replies = ref [] in
      let connect (core : Projects.Core.t) ~heard =
        let project = List.find (fun project -> port project = core.port) others in
        let closed, _ = Lwt.wait () in
        Lwt.return_ok
          {
            Relay.post =
              (fun json ->
                Hashtbl.replace posted project (json :: Option.value ~default:[] (Hashtbl.find_opt posted project));
                (match Yojson.Safe.Util.(member "kind" json, member "call" (member "payload" json)) with
                | `String "tool.call", `String call ->
                    heard ((Protocol.Trust_asked { runs = [ "greeting" ]; folder = Some project }));
                    heard ((Protocol.Source_changed { source = "greeting"; value = `Null }));
                    heard ((Protocol.Tool_answered { call; result = `Assoc [] }))
                | `String "browser.look", _ ->
                    heard
                      (Protocol.Browser_frame
                         { project = None; seq = port project; image = None; width = 1; height = 1; url = ""; title = ""; driver = Nobody_drives; pointers = []; marks = []; pins = 0; console = 0; network = 0 })
                | _ -> ());
                Lwt.return_unit);
            closed;
            close = (fun () -> Lwt.return_unit);
          }
      in
      let reach project =
        Lwt.return
          (match project with
          | project when project = window -> Ok Projects.Core.Here
          | project when List.mem project others -> Ok (Projects.Core.There (core project))
          | project -> Error (Protocol.Relay_refused { project; report = "unknown" }))
      in
      let relay =
        Relay.opened ~reach ~ready:(fun _ -> Lwt.return_unit) ~connect
          ~here:(fun command ->
            here := command :: !here;
            Lwt.return_unit)
          ~reply:(fun reply ->
            replies := reply :: !replies;
            Lwt.return_unit)
      in
      let watched = List.map (fun (project, source) -> Relay.Source.make ~project ("mcp:agents/chat?" ^ source)) sources in
      Lwt_main.run
        (let open Lwt.Syntax in
         let* () = Lwt_list.iter_s (fun (project, command) -> Option.fold ~none:Lwt.return_unit ~some:(Relay.send relay ~project) (Relay.Command.of_protocol command)) sent in
         let* () = Relay.watch relay watched in
         Lwt.pause ());
      let chat command = Option.is_some (Relay.Command.of_protocol command) in
      let commands project =
        List.filter_map
          (fun json -> match Yojson.Safe.Util.member "kind" json with `String ("tool.call" | "source.watch") -> None | _ -> Some json)
          (List.rev (Option.value ~default:[] (Hashtbl.find_opt posted project)))
      in
      List.for_all
        (fun project ->
          commands project = List.filter_map (fun (to_, command) -> if to_ = project && chat command then Some (Protocol.command_to_json command) else None) sent)
        others
      && List.rev !here = List.filter_map (fun (to_, command) -> if to_ = window && chat command then Some command else None) sent
      && List.length (List.filter (function Protocol.Problem { problem = Relay_refused _ } -> true | _ -> false) !replies)
         = List.length (List.filter (fun (to_, command) -> to_ = unknown && chat command) sent)
      && List.for_all (function Protocol.Trust_asked _ | Source_changed _ -> false | _ -> true) !replies
      && List.for_all
           (function Protocol.Browser_frame { project; seq; _ } -> Option.map port project = Some seq | _ -> true)
           !replies
      && List.for_all
           (fun (command : Protocol.command) -> match command with Widget_drop _ | Log_since _ -> not (chat command) | _ -> chat command)
           (List.map snd sent)
      && List.for_all
           (fun (source : Relay.Source.t) -> Relay.Source.of_string (Relay.Source.to_string source) |> Option.map (fun (back : Relay.Source.t) -> (back.project, back.source)) = Some (source.project, source.source))
           watched)

let answered =
  Test.make ~name:"a value a project's core sends for a watched source comes back under the page's own name for it, and only for a source the page watches"
    ~count:(Pbt.count 200)
    Gen.(pair (list_size (int_range 1 4) (pair (oneof_list others) (oneof_list [ "a"; "b"; "c é" ]))) (list_size (int_range 0 6) (pair (oneof_list others) (oneof_list [ "a"; "b"; "c é"; "z" ]))))
    (fun (watching, changes) ->
      let hearers = Hashtbl.create 4 and replies = ref [] in
      let connect (core : Projects.Core.t) ~heard =
        let project = List.find (fun project -> port project = core.port) others in
        Hashtbl.replace hearers project heard;
        let closed, _ = Lwt.wait () in
        Lwt.return_ok
          {
            Relay.post =
              (fun json ->
                (match Yojson.Safe.Util.(member "kind" json, member "call" (member "payload" json)) with
                | `String "tool.call", `String call -> heard ((Protocol.Tool_answered { call; result = `Assoc [] }))
                | _ -> ());
                Lwt.return_unit);
            closed;
            close = (fun () -> Lwt.return_unit);
          }
      in
      let relay =
        Relay.opened ~ready:(fun _ -> Lwt.return_unit)
          ~reach:(fun project -> Lwt.return_ok (Projects.Core.There (core project)))
          ~connect
          ~here:(fun _ -> Lwt.return_unit)
          ~reply:(fun reply ->
            replies := reply :: !replies;
            Lwt.return_unit)
      in
      let watched = List.map (fun (project, source) -> Relay.Source.make ~project source) watching in
      Lwt_main.run
        (let open Lwt.Syntax in
         let* () = Relay.watch relay watched in
         List.iter
           (fun (project, source) -> Option.iter (fun heard -> heard ((Protocol.Source_changed { source; value = `String source }))) (Hashtbl.find_opt hearers project))
           changes;
         Lwt.pause ());
      let expected =
        List.filter_map
          (fun (project, source) ->
            Option.map Relay.Source.to_string
              (List.find_opt (fun (watched : Relay.Source.t) -> watched.project = project && watched.source = source) watched))
          (List.filter (fun (project, _) -> Hashtbl.mem hearers project) changes)
      in
      List.rev_map (function Protocol.Source_changed { source; _ } -> source | _ -> "") !replies = expected)

let rewatched =
  Test.make ~name:"a command and a watch for a project whose core refuses the first links, as one taken over does while it restarts, reach it once it answers, with no problem said"
    ~count:(Pbt.count 4)
    Gen.(pair (oneof_list others) (int_range 0 2))
    (fun (project, refusals) ->
      let tried = ref 0 and watches = ref 0 and stops = ref 0 and replies = ref [] in
      let connect (_ : Projects.Core.t) ~heard =
        incr tried;
        match !tried > refusals with
        | false -> Lwt.return_error (Node.Wire.Unreachable "Connection refused")
        | true ->
            let closed, _ = Lwt.wait () in
            Lwt.return_ok
              {
                Relay.post =
                  (fun json ->
                    (match Yojson.Safe.Util.(member "kind" json, member "call" (member "payload" json)) with
                    | `String "tool.call", `String call -> heard (Protocol.Tool_answered { call; result = `Assoc [] })
                    | `String "source.watch", _ -> incr watches
                    | `String "goal.stop", _ -> incr stops
                    | _ -> ());
                    Lwt.return_unit);
                closed;
                close = (fun () -> Lwt.return_unit);
              }
      in
      let relay =
        Relay.opened ~ready:(fun _ -> Lwt.return_unit)
          ~reach:(fun project -> Lwt.return_ok (Projects.Core.There (core project)))
          ~connect
          ~here:(fun _ -> Lwt.return_unit)
          ~reply:(fun reply ->
            replies := reply :: !replies;
            Lwt.return_unit)
      in
      Lwt_main.run
        (let open Lwt.Syntax in
         let* () = Option.fold ~none:Lwt.return_unit ~some:(Relay.send relay ~project) (Relay.Command.of_protocol (Goal_stop { goal = Goal_id "g1" })) in
         Relay.watch relay [ Relay.Source.make ~project "mcp:agents/chat?a" ]);
      !tried = refusals + 1 && !stops = 1 && !watches = 1 && !replies = [])

let () = Pbt.run [ routed; answered; rewatched ]
