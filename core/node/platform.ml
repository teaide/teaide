module Os = struct
  type t = Linux [@name "Linux"] | Darwin [@name "Darwin"] [@@deriving json, eq, enumerate] [@@compact_variants]
end

module Machine = struct
  type t = X86_64 [@name "x86_64"] | Aarch64 [@name "aarch64"] | Arm64 [@name "arm64"] [@@deriving json, eq, enumerate] [@@compact_variants]
end

type t = { os : Os.t; machine : Machine.t } [@@deriving eq, enumerate]
type error = Unknown_os of string | Unknown_machine of string

let of_uname ~os ~machine =
  let os = String.trim os and machine = String.trim machine in
  match (Derived.Word.read Os.of_json os, Derived.Word.read Machine.of_json machine) with
  | Some os, Some machine -> Ok { os; machine }
  | None, _ -> Error (`Platform (Unknown_os os))
  | Some _, None -> Error (`Platform (Unknown_machine machine))

let local () =
  let said flag =
    let channel = Unix.open_process_args_in "uname" [| "uname"; flag |] in
    let line = Option.value ~default:"" (In_channel.input_line channel) in
    ignore (Unix.close_process_in channel);
    line
  in
  of_uname ~os:(said "-s") ~machine:(said "-m")

let to_string t = String.lowercase_ascii (Derived.Word.said Os.to_json t.os) ^ "-" ^ Derived.Word.said Machine.to_json t.machine
let said t = Derived.Word.said Os.to_json t.os ^ " " ^ Derived.Word.said Machine.to_json t.machine

let explained = function
  | Unknown_os os -> Printf.sprintf "uname -s says %S, a system TeaIDE has no build for" os
  | Unknown_machine machine -> Printf.sprintf "uname -m says %S, a processor TeaIDE has no build for" machine
