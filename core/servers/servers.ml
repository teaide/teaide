module Journal = struct
  type t = Goal of Protocol.goal_id | Question of Protocol.question_id | Review of Protocol.shot_id

  let recorded path =
    match In_channel.with_open_bin path In_channel.input_lines with
    | exception Sys_error _ -> []
    | lines ->
        List.filter_map
          (fun line ->
            match Yojson.Safe.from_string line with
            | exception Yojson.Json_error _ -> None
            | json -> Result.to_option (Driver.event_of_json json))
          lines

  let opened ~project subject =
    let folder, key =
      match subject with
      | Goal (Goal_id key) -> ("goals", key)
      | Question (Question_id key) -> ("questions", key)
      | Review (Shot_id key) -> ("reviews", key)
    in
    Option.fold
      ~none:
        (Job.Journal.kept (fun event ->
             let log = List.fold_left Filename.concat project [ ".teaide"; "log" ] in
             List.iter
               (fun directory -> match Sys.mkdir directory 0o755 with () -> () | exception Sys_error _ -> ())
               [ log; Filename.concat log folder ];
             (match
                Out_channel.with_open_gen [ Open_wronly; Open_append; Open_creat; Open_text ] 0o644
                  (List.fold_left Filename.concat log [ folder; key ^ ".jsonl" ])
                  (fun channel -> Out_channel.output_string channel (Yojson.Safe.to_string (Driver.event_to_json event) ^ "\n"))
              with
             | () -> ()
             | exception Sys_error _ -> ());
             Lwt.return_unit))
      ~some:(fun replayed -> Job.Journal.replayed (recorded (Filename.concat replayed (key ^ ".jsonl"))))
      (Option.bind (Sys.getenv_opt "TEAIDE_REPLAY_GOALS") (function "" -> None | replayed -> Some replayed))
end

let confined ~opened os =
  Os.withholding
    [
      {
        Tools.path = Result.get_ok (Tools.Path.of_string ".teaide");
        except = List.filter_map (fun path -> Result.to_option (Tools.Path.of_string path)) ([ "rules"; "threads"; "workspace"; "brief.md" ] @ opened);
      };
    ]
    os

let granted ~project ~apis ~untrusted = Os.untrusting untrusted (confined ~opened:[] (Os.granted project ~net:[] ~apis))

module Mounts = struct
  type access = Reads | Writes
  type state = Online | Offline of string
  type serving = Answering of (caller:Scheme.caller -> Scheme.request -> Scheme.response Lwt.t) | Stopped of string

  (** Who put a mount there: the core, which no app or machine replaces, or a guest. *)
  type holder = Core_kept | Guest

  (** One mount: its handle, access, holder, root built once, what answers it, how it last answered, who hears. *)
  type mount = {
    handle : string;
    access : access;
    holder : holder;
    root : (Tools.Root.t, string) result;
    mutable serving : serving;
    mutable state : state;
    heard : state -> unit;
  }

  type t = { mutable mounts : (string * mount) list }

  let settled mount state =
    match mount.state = state with
    | true -> ()
    | false ->
        mount.state <- state;
        mount.heard state

  let answered t ~name ~caller request =
    Option.fold
      ~none:(Lwt.return (Scheme.Unavailable ("nothing is mounted as /" ^ name)))
      ~some:(fun mount ->
        Lwt.map
          (fun (response : Scheme.response) ->
            settled mount
              (match response with Unavailable why -> Offline why | Listing _ | Contents _ | Done | Found _ | Ran _ | Cut _ | Stated _ | Missing _ | Refused _ | Unsupported -> Online);
            response)
          (match mount.serving with Answering answer -> answer ~caller request | Stopped why -> Lwt.return (Scheme.Unavailable why)))
      (List.assoc_opt name t.mounts)

  let placed t ~name ~handle access holder ~heard serving =
    let root =
      match name with
      | "steer" | "layer" -> Error ("/" ^ name ^ " is a name the core keeps for itself")
      | _ -> Tools.served ~name (fun ~caller request -> answered t ~name ~caller request)
    in
    let state = match (root, serving) with Error why, _ | Ok _, Stopped why -> Offline why | Ok _, Answering _ -> Online in
    t.mounts <- List.remove_assoc name t.mounts @ [ (name, { handle; access; holder; root; serving; state; heard }) ];
    heard state

  let mounted t ~name ~handle access ~heard serving =
    match List.assoc_opt name t.mounts with
    | Some { holder = Core_kept; _ } -> heard (Offline ("/" ^ name ^ " is a name the core keeps for itself"))
    | Some ({ holder = Guest; _ } as mount) when mount.access = access && String.equal mount.handle handle ->
        mount.serving <- serving;
        settled mount (match serving with Answering _ -> Online | Stopped why -> Offline why)
    | Some { holder = Guest; _ } | None -> placed t ~name ~handle access Guest ~heard serving

  let kept t ~name answer = placed t ~name ~handle:name Reads Core_kept ~heard:ignore (Answering answer)

  let unmounted t ~name =
    t.mounts <- List.filter (fun (named, mount) -> not (String.equal named name) || mount.holder = Core_kept) t.mounts

  let offline t path =
    List.find_map
      (fun (name, mount) ->
        match (mount.state, String.equal path ("/" ^ name) || String.starts_with ~prefix:("/" ^ name ^ "/") path) with
        | Offline why, true -> Some ("/" ^ name, why)
        | (Online | Offline _), _ -> None)
      t.mounts

  let named t = List.map fst t.mounts

  let outside t os =
    List.filter
      (function
        | Handler.Answers _ -> true
        | Root name -> Option.fold ~none:true ~some:(fun mount -> match mount.holder with Core_kept -> false | Guest -> true) (List.assoc_opt name t.mounts))
      (Os.untrusted os)

  let granted t ~project ~apis ~untrusted =
    Os.untrusting untrusted
      (confined ~opened:[]
         (List.fold_left
            (fun os (_, mount) ->
              Result.fold ~ok:Fun.id
                ~error:(fun why ->
                  settled mount (Offline why);
                  os)
                (Result.bind mount.root (fun root ->
                     Result.bind (Os.rooting root os) (fun (os, path) ->
                         Os.granting [ (mount.handle, Kernel.Handle.granted (Under path) (match mount.access with Reads -> [ Read ] | Writes -> [ Read; Write ])) ] os))))
            (Os.granted project ~net:[] ~apis) t.mounts))
end

module Core = struct
  (** Whether the root is served to [teagent --attach], and where. *)
  type serving = Unserved | Serving of { socket : string; server : unit Lwt.t }

  type t = { widest : Mounts.t -> Os.t; mounts : Mounts.t; mutable root : Job.t; mutable serving : serving }

  let rooted os = Job.root ~name:"teaide" ~clock:Lwt_unix.sleep ~journal:Job.Journal.unkept (Os.calling (Named "person") os) Job.Quota.unlimited

  let started ~widest =
    let mounts = { Mounts.mounts = [] } in
    { widest; mounts; root = rooted (widest mounts); serving = Unserved }

  let mounts t = t.mounts

  let listened t socket =
    (match t.serving with Unserved -> () | Serving { server; _ } -> Lwt.cancel server);
    t.serving <-
      Serving
        {
          socket;
          server =
            Lwt.catch
              (fun () ->
                let serving = Attach.served t.root ~socket in
                Sys.set_signal Sys.sigpipe (Sys.Signal_handle ignore);
                serving)
              (function
                | Lwt.Canceled -> Lwt.return_unit
                | error -> Lwt.return (prerr_endline ("teaide: nothing can attach to the core at " ^ socket ^ ": " ^ Printexc.to_string error)));
        }

  let served t ~project =
    let folder = Filename.concat project ".teaide" in
    let socket =
      match Filename.concat folder "kernel.sock" with
      | inside when String.length inside < 104 -> inside
      | _ ->
          Filename.concat
            (Option.value ~default:(Filename.get_temp_dir_name ()) (Option.bind (Sys.getenv_opt "XDG_RUNTIME_DIR") (function "" -> None | runtime -> Some runtime)))
            ("teaide-" ^ Digest.to_hex (Digest.string project) ^ ".sock")
    in
    (match Sys.mkdir folder 0o755 with () -> () | exception Sys_error _ -> ());
    at_exit (fun () -> match Sys.remove socket with () -> () | exception Sys_error _ -> ());
    listened t socket

  let child t ~name ~journal os quota =
    let own () = Job.root ~name ~clock:Lwt_unix.sleep ~journal os quota in
    let under root = Job.child ~name root ~journal os quota in
    match under t.root with
    | Ok job -> job
    | Error _ -> (
        let widest = t.widest t.mounts in
        match Os.within ~parent:widest os with
        | Error _ -> own ()
        | Ok _ ->
            t.root <- rooted widest;
            (match t.serving with Unserved -> () | Serving { socket; _ } -> listened t socket);
            Result.fold ~ok:Fun.id ~error:(fun _ -> own ()) (under t.root))
end

module Meter = struct
  type heard = Began | Streamed of Streaming.Event.t | Over
  type spent = { usage : Llm.usage; counted : Model.counted; thinking : string; seconds : float; cue : Model.cue; model : string; cost : float option }

  (** One conversation: teagent's server for it and the host's fault behind its last failed turn. *)
  type conversation = { served : Server.Model.t; fault : Protocol.model_fault option ref }

  type t = {
    model : Model.t;
    select : Model.cue -> Model.t option;
    job : Job.t;
    charged : spent -> unit;
    heard : heard -> unit;
    session : Model.t -> Model.chat option;  (** The live session a turn with no chat of its own runs in, if any. *)
    mutable conversations : ((Model.cue * string option * Model.t) * conversation) list;
  }

  let metered ?(select = fun _ -> None) ?(session = fun _ -> None) model job ~charged ~heard =
    { model; select; job; charged; heard; session; conversations = [] }

  let charged ~fresh ~cached ~output = fresh + output + ((cached + 9) / 10)

  let quota ~tokens =
    Result.value ~default:Job.Quota.unlimited (Job.Quota.of_limits ~steps:max_int ~tokens:(max 0 tokens) ~seconds:max_int ~shells:max_int)

  let bounded core ~name ~project ~journal ~tokens model =
    metered model (Core.child core ~name ~journal (Os.only [ Os.Model ] (granted ~project ~apis:[] ~untrusted:[])) (quota ~tokens)) ~charged:ignore ~heard:ignore

  let named meter name =
    metered ~select:(fun cue -> Option.map (fun model -> Model.named model name) (meter.select cue)) ~session:meter.session
      (Model.named meter.model name) meter.job ~charged:meter.charged ~heard:meter.heard

  let turn meter ?model ~cue ?stable ?control ?action ?tools ?chat ~system history =
    let model = match model with Some model -> model | None -> Option.value ~default:meter.model (meter.select cue) in
    let opening = Option.fold ~none:"" ~some:(fun stable -> stable ^ "\n\n") stable in
    let conversation =
      match List.assoc_opt (cue, stable, model) meter.conversations with
      | Some conversation -> conversation
      | None ->
          let fault = ref None in
          let conversation =
            {
              fault;
              served =
                Server.Model.served ~longest:Model.longest ~cache_life:(Model.cache_life model) ~clock:Unix.gettimeofday (fun ~system ~limit messages ->
                    let began = Unix.gettimeofday () in
                    Lwt.map
                      (function
                        | Ok ({ reply; counted; thinking; cost } : Model.answer) ->
                            meter.charged
                              { usage = reply.usage; counted; thinking; seconds = Unix.gettimeofday () -. began; cue; model = Model.chosen model; cost };
                            Ok reply
                        | Error (`Model problem) ->
                            fault := Some problem;
                            Error (`Llm (Llm.Transport "model")))
                      (Model.turn model ~cue ?stable ?control ?action ?tools
                         ?chat:(Option.fold ~none:(meter.session model) ~some:Option.some chat)
                         ~heard:(fun event -> meter.heard (Streamed event))
                         ~limit
                         ~system:(String.sub system (String.length opening) (String.length system - String.length opening))
                         messages));
            }
          in
          meter.conversations <-
            ((cue, stable, model), conversation)
            :: List.filter (fun ((there, prefix, _), _) -> there <> cue || prefix <> stable) meter.conversations;
          conversation
    in
    conversation.fault := None;
    meter.heard Began;
    Lwt.finalize
      (fun () ->
        Lwt.map
          (function
            | Ok reply -> Ok reply
            | Error (`Killed reason) -> Error (`Killed reason)
            | Error (`Exhausted counted) -> Error (`Killed (Job.explained (Exhausted { counted; over = 0 })))
            | Error (`Llm problem) ->
                Error (`Model (Option.value !(conversation.fault) ~default:(Protocol.Request_failed { report = Llm.explained problem }))))
          (Server.Model.turn conversation.served meter.job ~system:(opening ^ system) history))
      (fun () ->
        meter.heard Over;
        Lwt.return_unit)
end

module Turn = struct
  type said = Said of Llm.message [@@unboxed]

  let person text = Said { Llm.role = User; parts = [ Text text ] }
  let model text = Said { Llm.role = Assistant; parts = [ Text text ] }

  let asked meter ~cue ?stable ~system history =
    Lwt.map
      (Result.map (fun (reply : Llm.reply) -> reply.text))
      (Meter.turn meter ~cue ?stable ~system (List.map (fun (Said message) -> message) history))
end

module Root = struct
  type t = Inside of string list | Outside of string

  let placed ~project folder =
    let under = Filename.concat project "" in
    match String.starts_with ~prefix:under folder with
    | true ->
        Inside (List.filter (fun name -> name <> "") (String.split_on_char '/' (String.sub folder (String.length under) (String.length folder - String.length under))))
    | false -> Outside folder

  let directory ~project = function Inside names -> List.fold_left Filename.concat project names | Outside folder -> folder

  let granted ~project folder =
    let os =
      confined
        ~opened:(match folder with Inside (".teaide" :: (_ :: _ as names)) -> [ String.concat "/" names ] | Inside _ | Outside _ -> [])
        (Os.granted project ~net:[])
    in
    Result.map_error
      (fun report -> `Root report)
      (Result.bind
         (match folder with
         | Inside names ->
             Result.map
               (fun path -> (os, path))
               (Result.map_error
                  (fun (`Tools (Tools.Not_found report | Denied report | Conflict report | Unavailable report)) -> "not a folder of the project: " ^ report)
                  (Tools.Path.of_string (String.concat "/" names)))
         | Outside directory -> Os.binding "layer" directory os)
         (fun (os, path) ->
           Result.map
             (fun os -> (Os.only [ Os.Run ] os, path))
             (Os.granting [ ("layer", Kernel.Handle.granted (Under path) [ Read; Write ]) ] os)))
end
