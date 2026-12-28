open Lwt.Syntax

module Idle = struct
  type t = Running of int | Idle_since of float | Stopped
  type event = Began | Ended of float | Checked of float
  type verdict = Keep | Stop

  let started now = Idle_since now

  let step ~idle t event =
    match (t, event) with
    | Stopped, (Began | Ended _ | Checked _) -> (Stopped, Keep)
    | Running turns, Began -> (Running (turns + 1), Keep)
    | Idle_since _, Began -> (Running 1, Keep)
    | Running 1, Ended at -> (Idle_since at, Keep)
    | Running turns, Ended _ -> (Running (turns - 1), Keep)
    | Idle_since _, Ended at -> (Idle_since at, Keep)
    | Running _, Checked _ -> (t, Keep)
    | Idle_since since, Checked now when now -. since >= idle -> (Stopped, Stop)
    | Idle_since _, Checked _ -> (t, Keep)
end

type process = Codex of Codex_server.t | Claude of Claude_live.t
type wanted = { runtime : Native_session.runtime; started_with : string; session : Native_session.Id.t option }

(** A chat's running process: what it was started for, the session it holds, how it stands, and how to stop it. *)
type entry = {
  process : process;
  runtime : Native_session.runtime;
  started_with : string;
  mutable session : Native_session.Id.t option;
  mutable idle : Idle.t;
  stop : unit -> unit Lwt.t;
}

type t = {
  idle : float;
  chats : (string, entry) Hashtbl.t;
  starting : (string, unit Lwt.t) Hashtbl.t;  (** The chats whose process is starting, until it is among [chats] or failed. *)
}

let create ~idle = { idle; chats = Hashtbl.create 8; starting = Hashtbl.create 8 }

let stopped t ~chat (entry : entry) =
  (match Hashtbl.find_opt t.chats chat with Some held when held == entry -> Hashtbl.remove t.chats chat | Some _ | None -> ());
  entry.idle <- fst (Idle.step ~idle:t.idle entry.idle (Checked infinity));
  Lwt.catch entry.stop (fun _ -> Lwt.return_unit)

let using t ~chat (wanted : wanted) ~start turn =
  let stopping_when_idle (entry : entry) =
    Lwt.async (fun () ->
        let* () = Lwt_unix.sleep t.idle in
        let idle, verdict = Idle.step ~idle:t.idle entry.idle (Checked (Unix.gettimeofday ())) in
        entry.idle <- idle;
        match verdict with Stop -> stopped t ~chat entry | Keep -> Lwt.return_unit)
  in
  let live entry = match entry.process with Codex server -> Codex_server.live server | Claude claude -> Claude_live.live claude in
  let fitting =
    Option.bind (Hashtbl.find_opt t.chats chat) (fun entry ->
        match (entry.runtime = wanted.runtime && String.equal entry.started_with wanted.started_with, live entry, entry.session, wanted.session) with
        | true, `Live, Some held, Some session when Native_session.Id.equal held session -> Some entry
        | _ -> None)
  in
  let* entry =
    match fitting with
    | Some entry -> Lwt.return_ok entry
    | None ->
        let* () = Option.fold ~none:Lwt.return_unit ~some:(stopped t ~chat) (Hashtbl.find_opt t.chats chat) in
        let begun =
          let+ started = start () in
          Result.map
          (fun (process, closing) ->
            let entry =
              {
                process;
                runtime = wanted.runtime;
                started_with = wanted.started_with;
                session = None;
                idle = Idle.started (Unix.gettimeofday ());
                stop =
                  (fun () ->
                    let* () = match process with Codex server -> Codex_server.closed server | Claude claude -> Claude_live.closed claude in
                    closing ());
              }
            in
            Hashtbl.replace t.chats chat entry;
            stopping_when_idle entry;
            entry)
          started
        in
        let settled = Lwt.catch (fun () -> Lwt.map ignore begun) (fun _ -> Lwt.return_unit) in
        Hashtbl.replace t.starting chat settled;
        Lwt.on_success settled (fun () -> match Hashtbl.find_opt t.starting chat with Some known when known == settled -> Hashtbl.remove t.starting chat | Some _ | None -> ());
        Lwt.protected begun
  in
  match entry with
  | Error _ as error -> Lwt.return error
  | Ok entry ->
      entry.idle <- fst (Idle.step ~idle:t.idle entry.idle Began);
      let* outcome =
        Lwt.finalize
          (fun () -> turn entry.process)
          (fun () ->
            entry.idle <- fst (Idle.step ~idle:t.idle entry.idle (Ended (Unix.gettimeofday ())));
            stopping_when_idle entry;
            Lwt.return_unit)
      in
      let* () = match (outcome, live entry) with Error _, `Closed -> stopped t ~chat entry | (Ok _ | Error _), (`Live | `Closed) -> Lwt.return_unit in
      Lwt.return (Result.map (fun (result, session) -> entry.session <- Some session; result) outcome)

let running t = Hashtbl.fold (fun chat _ chats -> chat :: chats) t.chats []

let ended t ~chat =
  let* () = Option.value ~default:Lwt.return_unit (Hashtbl.find_opt t.starting chat) in
  Option.fold ~none:Lwt.return_unit ~some:(stopped t ~chat) (Hashtbl.find_opt t.chats chat)
