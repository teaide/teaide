open Jsonkit.Primitives

type clip = { clip : string; milliseconds : int; recorded : int; address : string } [@@deriving json]

type recorder =
  | Idle [@name "idle"]
  | Asking [@name "asking"]
  | Recording of { milliseconds : int } [@name "recording"]
  | Stopped of clip [@name "stopped"]
  | Denied [@name "denied"]
  | Unavailable of { report : string } [@name "unavailable"]
[@@deriving json] [@@compact_variants]

let of_clip widget (clip : Clip.t) =
  {
    clip = Clip.Id.to_string clip.id;
    milliseconds = Clip.Duration.milliseconds clip.duration;
    recorded = int_of_float (clip.recorded *. 1000.);
    address = Shelf.address widget clip.id;
  }

let of_recorder widget : Recorder.t -> recorder = function
  | Idle -> Idle
  | Asking _ | Opening _ -> Asking
  | Recording clip -> Recording { milliseconds = Clip.Duration.milliseconds (Takes.heard clip) }
  | Stopped clip -> Stopped (of_clip widget clip)
  | Denied _ -> Denied
  | Unavailable { report; _ } -> Unavailable { report }
