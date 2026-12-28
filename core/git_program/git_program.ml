open Lwt.Syntax

type error = Not_installed
type ran = { status : Unix.process_status; out : string; err : string }

let explained Not_installed = "git is not installed: no git program is on the PATH"

let located path =
  Option.to_result ~none:(`Git_program Not_installed)
    (List.find_map
       (fun dir ->
         let program = Filename.concat dir "git" in
         match (Unix.stat program, Unix.access program [ Unix.X_OK ]) with
         | { st_kind = S_REG; _ }, () -> Some program
         | _, () -> None
         | exception Unix.Unix_error _ -> None)
       (String.split_on_char ':' (Option.value ~default:"" path)))

let plainly arguments = "-c" :: "core.quotePath=false" :: arguments

let run ?cwd ?(env = []) ?(input = "") arguments =
  match located (Sys.getenv_opt "PATH") with
  | Error _ as missing -> Lwt.return missing
  | Ok program ->
      let environment = Array.append (Array.of_list (List.map (fun (key, value) -> key ^ "=" ^ value) env)) (Unix.environment ()) in
      Lwt.map Result.ok
        (Children.within ?cwd ~env:environment (program, Array.of_list ("git" :: plainly arguments)) (fun process ->
             let given = Lwt.finalize (fun () -> Lwt_io.write process#stdin input) (fun () -> Lwt_io.close process#stdin) in
             let* (), (out, err) = Lwt.both given (Lwt.both (Lwt_io.read process#stdout) (Lwt_io.read process#stderr)) in
             Lwt.map (fun status -> { status; out; err }) process#status))

let read ~input ~errors arguments consume =
  Result.map (fun program -> Child_output.read ~input ~errors program (plainly arguments) consume) (located (Sys.getenv_opt "PATH"))
