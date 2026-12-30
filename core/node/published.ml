type t = { name : string; folder : string; url : string; sums : string }

(** A processor as Debian and the release's file names call it. *)
type arch = Amd64 [@name "amd64"] | Arm64 [@name "arm64"] [@@deriving to_json] [@@compact_variants]

let of_platform ~version (platform : Platform.t) =
  let base = Option.value (Option.map Derived.Words.said (Option.bind (Sys.getenv_opt "TEAIDE_DOWNLOAD_BASE") Derived.Words.of_string)) ~default:(Release.download version) in
  let published arch =
    let folder = Printf.sprintf "teaide-%s-linux-%s" version (Derived.Word.said arch_to_json arch) in
    let name = folder ^ ".tar.gz" in
    { name; folder; url = base ^ "/" ^ name; sums = base ^ "/SHA256SUMS" }
  in
  match platform with
  | { os = Linux; machine = X86_64 } -> Some (published Amd64)
  | { os = Linux; machine = Aarch64 | Arm64 } -> Some (published Arm64)
  | { os = Darwin; _ } -> None

type heard = Out of string | Not_out | Unclear of string

let heard t status text =
  match (Status.kind status, status) with
  | Successful, _ -> (
      let listed =
        List.filter_map
          (fun line ->
            Option.join
              (Scanf.sscanf_opt line "%[0-9a-f]%[ *]%[^\r]" (fun hex _ name ->
                   match String.length hex with 64 -> Some (name, hex) | _ -> None)))
          (String.split_on_char '\n' text)
      in
      match listed with
      | [] -> Unclear "the answer was not a list of checksums"
      | _ :: _ -> Option.fold ~none:Not_out ~some:(fun hex -> Out hex) (List.assoc_opt t.name listed))
  | _, Named (Not_found | Gone) -> Not_out
  | _, _ -> Unclear ("HTTP " ^ string_of_int (Status.code status))
