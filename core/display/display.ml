module Lane = struct
  type 'tree painted = Blank | Painted of { version : int; tree : 'tree }
  type 'tree flight = Landed | Flying of { version : int; tree : 'tree }
  type 'tree t = { sight : Protocol.visibility; painted : 'tree painted; flight : 'tree flight }
  type 'tree frame = { base : int; from : 'tree option; version : int; tree : 'tree }

  let empty = { sight = Hidden; painted = Blank; flight = Landed }
  let held ~version tree lane = { lane with painted = Option.fold ~none:Blank ~some:(fun tree -> Painted { version; tree }) tree; flight = Landed }
  let seen sight lane = { lane with sight }

  let acked version lane =
    match lane.flight with
    | Flying flying when flying.version = version -> { lane with painted = Painted { version; tree = flying.tree }; flight = Landed }
    | Flying _ | Landed -> lane

  let painted lane = match lane.painted with Blank -> 0 | Painted painted -> painted.version
  let flying lane = match lane.flight with Landed -> None | Flying flying -> Some flying.version
  let sight lane = lane.sight

  let next ~latest lane =
    match (lane.sight, lane.flight, latest) with
    | Protocol.Shown, Landed, Some (version, tree) when version <> painted lane ->
        ( { lane with flight = Flying { version; tree } },
          Some
            {
              base = painted lane;
              from = (match lane.painted with Blank -> None | Painted painted -> Some painted.tree);
              version;
              tree;
            } )
    | (Shown | Hidden), (Landed | Flying _), (Some _ | None) -> (lane, None)
end

(** A frame the kernel keeps, with the length of its tree's text. *)
type kept = { version : int; tree : Yojson.Safe.t; length : int Lazy.t }

(** What a session's socket is: open and only listening, as the daemon's is; open and drawing surfaces; or closed. *)
type standing = Listening | Drawing | Detached

(** Whether a surface's frames reach a compositor: sent, or withheld from it. *)
type reach = Sent | Withheld

type t = {
  surfaces : (string, kept list) Hashtbl.t;  (** Each surface's latest frames, newest first, at most four. *)
  behind : (string, unit) Hashtbl.t;
      (** The surfaces whose model moved on since their latest frame: withheld until drawn again, so a compositor that shows one is not sent the old frame and then the new. *)
  sessions : (int, session) Hashtbl.t;
  clock : int ref;  (** The last version given, seeded with the start time in microseconds. *)
  counter : int ref;
  sighting : unit Lwt_condition.t;
}

and session = {
  id : int;
  display : t;
  send : Protocol.reply -> unit Lwt.t;
  alias : string -> string;
  reaches : Protocol.widget_id -> reach;  (** Whether a surface's frames may go to this compositor at all. *)
  names : (string, string) Hashtbl.t;
  lanes : (string, kept Lane.t) Hashtbl.t;
  mutable standing : standing;
}

let create () =
  {
    surfaces = Hashtbl.create 64;
    behind = Hashtbl.create 16;
    sessions = Hashtbl.create 4;
    clock = ref (int_of_float (Unix.gettimeofday () *. 1e6));
    counter = ref 0;
    sighting = Lwt_condition.create ();
  }

let lane session key = Option.value ~default:Lane.empty (Hashtbl.find_opt session.lanes key)

let advanced session key =
  match session.reaches (Protocol.Widget_id key) with
  | Withheld -> ()
  | Sent ->
  let lane, frame =
    Lane.next
      ~latest:
        (Option.fold
           ~some:(fun () -> None)
           ~none:(Option.bind (Hashtbl.find_opt session.display.surfaces key) (function [] -> None | kept :: _ -> Some (kept.version, kept)))
           (Hashtbl.find_opt session.display.behind key))
      (lane session key)
  in
  Hashtbl.replace session.lanes key lane;
  Option.iter
    (fun (frame : kept Lane.frame) ->
      let full = `List [ Wire.edit_json (Set { path = []; value = frame.tree.tree }) ] in
      let base, edits =
        Option.fold ~none:(0, full)
          ~some:(fun (from : kept) ->
            let edits = `List (List.map Wire.edit_json (Wire.diff from.tree frame.tree.tree)) in
            if String.length (Yojson.Safe.to_string edits) > Lazy.force frame.tree.length then (0, full) else (frame.base, edits))
          frame.from
      in
      Telemetry.Metric.add (if base = 0 then Widget_trees else Widget_patches) 1 [ ("teaide.widget", `String key) ];
      Lwt.async (fun () ->
          Lwt.catch
            (fun () ->
              session.send
                (Protocol.Display_frame { surface = Widget_id (Option.value ~default:key (Hashtbl.find_opt session.names key)); version = frame.version; base; edits }))
            (fun _ -> Lwt.return_unit)))
    frame

let publish t (Protocol.Widget_id key) tree =
  Hashtbl.remove t.behind key;
  match Hashtbl.find_opt t.surfaces key with
  | Some (kept :: _) when Yojson.Safe.equal kept.tree tree ->
      Hashtbl.iter (fun _ session -> advanced session key) t.sessions;
      kept.version
  | known ->
      incr t.clock;
      let kept = { version = !(t.clock); tree; length = lazy (String.length (Yojson.Safe.to_string tree)) } in
      Hashtbl.replace t.surfaces key (List.filteri (fun at _ -> at < 4) (kept :: Option.value ~default:[] known));
      Hashtbl.iter (fun _ session -> advanced session key) t.sessions;
      kept.version

let behind t (Protocol.Widget_id key) = Hashtbl.replace t.behind key ()

let shown t (Protocol.Widget_id key) =
  if Hashtbl.fold (fun _ session found -> found || Lane.sight (lane session key) = Shown) t.sessions false then Protocol.Shown else Hidden

let sighted t = Lwt_condition.wait t.sighting

(** Whether any compositor draws surfaces. *)
type presence = Attended | Unattended

let presence t =
  Hashtbl.fold (fun _ session presence -> match session.standing with Drawing -> Attended | Listening | Detached -> presence) t.sessions Unattended

let attach t ?(alias = Fun.id) ?(reaches = fun _ -> Sent) ~send () =
  incr t.counter;
  let session = { id = !(t.counter); display = t; send; alias; reaches; names = Hashtbl.create 4; lanes = Hashtbl.create 32; standing = Listening } in
  Hashtbl.replace t.sessions session.id session;
  session

let attached session change =
  match session.standing with
  | Listening | Drawing ->
      session.standing <- Drawing;
      change ()
  | Detached -> ()

let keyed session asked =
  let key = session.alias asked in
  if key <> asked then Hashtbl.replace session.names key asked;
  key

let held session surfaces =
  attached session (fun () ->
      List.iter
        (fun ({ surface = Widget_id asked; have } : Protocol.held) ->
          let key = keyed session asked in
          let known =
            Option.bind (Hashtbl.find_opt session.display.surfaces key) (List.find_opt (fun (kept : kept) -> kept.version = have))
          in
          Hashtbl.replace session.lanes key (Lane.held ~version:have known (lane session key));
          advanced session key)
        surfaces)

let acked session painted =
  attached session (fun () ->
      List.iter
        (fun ({ surface = Widget_id asked; version } : Protocol.painted) ->
          let key = keyed session asked in
          Hashtbl.replace session.lanes key (Lane.acked version (lane session key));
          advanced session key)
        painted)

let seen session (Protocol.Widget_id asked) sight =
  attached session (fun () ->
      let key = keyed session asked in
      let surface = Protocol.Widget_id key in
      let before = shown session.display surface in
      Hashtbl.replace session.lanes key (Lane.seen sight (lane session key));
      (match (before, sight) with
      | Hidden, Shown -> Lwt_condition.broadcast session.display.sighting ()
      | Shown, (Shown | Hidden) | Hidden, Hidden -> ());
      advanced session key)

let detach session =
  session.standing <- Detached;
  Hashtbl.remove session.display.sessions session.id;
  Hashtbl.reset session.lanes
