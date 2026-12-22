open Jsonkit.Primitives

type port = Ssh_default [@name "default"] | Port of int [@name "port"] [@@deriving to_json] [@@compact_variants]

type t = {
  alias : string;
  user : string option; [@option]
  address : string option; [@option]
  port : port;
  through : string option; [@option]
  key : string option; [@option]
}
[@@deriving to_json]

let of_options ~home ~exists ~alias text =
  let options =
    List.filter_map
      (fun line -> match String.index_opt line ' ' with Some at -> Some (String.sub line 0 at, String.trim (String.sub line (at + 1) (String.length line - at - 1))) | None -> None)
      (String.split_on_char '\n' text)
  in
  let first name = Option.bind (List.assoc_opt name options) (function "" | "none" -> None | value -> Some value) in
  let shown path =
    match String.starts_with ~prefix:(home ^ "/") path with true -> "~" ^ String.sub path (String.length home) (String.length path - String.length home) | false -> path
  in
  let expanded path = match String.starts_with ~prefix:"~/" path with true -> home ^ String.sub path 1 (String.length path - 1) | false -> path in
  {
    alias;
    user = first "user";
    address = first "hostname";
    port = Option.fold ~none:Ssh_default ~some:(function 22 -> Ssh_default | port -> Port port) (Option.bind (first "port") int_of_string_opt);
    through = first "proxyjump";
    key = Option.map shown (List.find_opt exists (List.filter_map (fun (name, value) -> match name with "identityfile" -> Some (expanded value) | _ -> None) options));
  }

let all ~home =
  let config = Filename.concat (Filename.concat home ".ssh") "config" in
  let read_from = match Unix.getpwuid (Unix.getuid ()) with entry when String.equal entry.pw_dir home -> [] | _ | (exception Not_found) -> [ "-F"; config ] in
  Lwt_list.map_p
    (fun (entry : Ssh_config.entry) ->
      let argv = [ "ssh" ] @ read_from @ [ "-G"; "--"; entry.alias ] in
      let program = Option.value ~default:"ssh" (Option.map Derived.Words.said (Option.bind (Sys.getenv_opt "TEAIDE_SSH") Derived.Words.of_string)) in
      Lwt.map
        (fun text -> of_options ~home ~exists:Sys.file_exists ~alias:entry.alias text)
        (Lwt.catch (fun () -> Lwt_process.pread ~stderr:`Dev_null (program, Array.of_list argv)) (fun _ -> Lwt.return "")))
    (Ssh_config.parsed ~home Ssh_config.on_disk config)
