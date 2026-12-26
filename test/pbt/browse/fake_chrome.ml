open Jsonkit.Primitives

(** The commands this Chrome answers with more than an empty result. *)
module Asked = struct
  type t = Create_target [@name "Target.createTarget"] | Attach_to_target [@name "Target.attachToTarget"] | Navigate [@name "Page.navigate"] | Start_screencast [@name "Page.startScreencast"]
  [@@deriving of_json] [@@compact_variants]
end

type created = { target_id : string [@key "targetId"] } [@@deriving to_json]
type attached = { session_id : string [@key "sessionId"] } [@@deriving to_json]
type answer = { id : int; result : Derived.Foreign.t } [@@deriving to_json]
type refusal = { code : int; message : string } [@@deriving to_json]
type refused = { id : int; error : refusal } [@@deriving to_json]
type screen = { width : float; [@key "deviceWidth"] height : float [@key "deviceHeight"] } [@@deriving to_json]
type picture = { metadata : screen;  data : string; frame : int [@key "sessionId"] } [@@deriving to_json]
type told = { method_ : string; [@key "method"] session_id : string; [@key "sessionId"] params : Derived.Foreign.t } [@@deriving to_json]
type going = { url : string [@default "about:blank"] } [@@deriving of_json]
type frame = { url : string } [@@deriving to_json]
type navigated = { frame : frame } [@@deriving to_json]

let () =
  let input = In_channel.open_bin "/dev/fd/3" and output = Out_channel.open_bin "/dev/fd/4" in
  let send json =
    Out_channel.output_string output (Yojson.Basic.to_string json ^ "\000");
    Out_channel.flush output
  in
  let empty = Derived.Foreign.taken Derived.no_fields in
  let answered id result = send (answer_to_json { id; result }) in
  let casts = ref 0 in
  let rec read buffer =
    match In_channel.input_char input with
    | None -> ()
    | Some '\000' ->
        (match Derived.parsed Devtools.message_of_json (Buffer.contents buffer) with
        | Ok { id = Some id; method_ = Some name; params; _ } -> (
            match Derived.Word.read Asked.of_json name with
            | Some Create_target -> answered id (Derived.Foreign.of_json (created_to_json { target_id = "target" }))
            | Some Attach_to_target -> answered id (Derived.Foreign.of_json (attached_to_json { session_id = "tab" }))
            | Some Navigate ->
                let url = Option.fold ~none:"about:blank" ~some:(fun ({ url } : going) -> url) (Option.bind params (fun params -> Result.to_option (Derived.Foreign.read going_of_json params))) in
                answered id empty;
                send (told_to_json { method_ = "Page.frameNavigated"; session_id = "tab"; params = Derived.Foreign.of_json (navigated_to_json { frame = { url } }) });
                send (told_to_json { method_ = "Page.loadEventFired"; session_id = "tab"; params = empty })
            | Some Start_screencast -> (
                incr casts;
                match !casts with
                | 1 -> send (refused_to_json { id; error = { code = -32000; message = "Not attached to an active page" } })
                | _ ->
                    answered id empty;
                    send (told_to_json { method_ = "Page.screencastFrame"; session_id = "tab"; params = Derived.Foreign.of_json (picture_to_json { metadata = { width = 960.; height = 600. }; data = "cGljdHVyZQ=="; frame = 1 }) }))
            | None -> answered id empty)
        | Ok _ | Error _ -> ());
        Buffer.clear buffer;
        read buffer
    | Some c ->
        Buffer.add_char buffer c;
        read buffer
  in
  read (Buffer.create 4096)
