open Puppetx

module Profile = struct
  let runner ~repository ~name =
    let%klass runner =
      let version = "2.339.1" in
      let sha256 = "54f810059f43463d2caf9d57fec2fc04fab8f57fd207c6d77be57ff7f07ba11f" in
      let tarball = "actions-runner-linux-x64-" ^ version ^ ".tar.gz" in
      let home = {%path|/home/runner|} in
      let installed = Path.(home / "actions-runner") in
      let token = Path.(home / "registration-token") in
      let account = user "runner" ~account:`Regular ~home ~managehome:`Managed ~shell:{%path|/bin/bash|} in
      let directory = file installed ~ensure:`Directory ~mode:{%mode|rwx------|} ~owner:"runner" ~group:"runner" ~require:[ account ] in
      let placed = Placed.file ~owner:account token in
      let unpacked =
        exec "actions runner" ~provider:`Shell ~user:"runner" ~cwd:installed
          ~command:
            (Printf.sprintf
               "/usr/bin/curl -fsSL -o %s https://github.com/actions/runner/releases/download/v%s/%s && /usr/bin/printf '%%s  %%s\\n' %s %s | /usr/bin/sha256sum -c - && /usr/bin/tar xzf %s && /usr/bin/rm %s"
               tarball version tarball sha256 tarball tarball tarball)
          ~guard:(`Creates Path.(installed / "config.sh"))
          ~require:[ directory ]
      in
      let registered =
        exec "runner registered" ~provider:`Shell ~user:"runner" ~cwd:installed
          ~command:
            (Printf.sprintf
               "./config.sh --unattended --url %s --token \"$(/usr/bin/cat %s)\" --name %s --labels %s --replace"
               repository (Path.to_string token) name name)
          ~guard:(`Creates Path.(installed / ".runner"))
          ~require:[ unpacked; placed ]
      in
      Resources.concat
        [
          [
          packages [ "ca-certificates"; "curl"; "git"; "sudo"; "tar"; "libicu74" ];
          account;
          file {%path|/etc/sudoers.d/runner|} ~mode:{%mode|r--r-----|} ~owner:"root" ~group:"root"
            ~ensure:(`Content "runner ALL=(ALL) NOPASSWD:ALL\n") ~validate:"/usr/sbin/visudo -cf" ~require:[ account ];
          directory;
          placed;
          unpacked;
          registered;
          Systemd.service "actions-runner" ~description:"TeaIDE's GitHub Actions jobs, as a self-hosted runner"
            ~user:account ~command:[ Path.to_string Path.(installed / "run.sh") ] ~after:[ `Network_online ]
            ~restart:`Always ~restart_seconds:10 ~sandbox:[] ~subscribe:[ registered ];
          ];
        ]
    in
    runner
end

let () =
  let usage = "site OUT: writes the runner machine's Puppet to OUT (docs/release.md, \"CI and releases\")" in
  let out = ref None in
  Arg.parse [] (fun dir -> out := Some dir) usage;
  match !out with
  | None ->
      prerr_endline usage;
      exit 2
  | Some dir -> (
      match
        Site.make ~policies:[ `No_root_login; `No_lockout; `Listeners_reachable; `Minimal_exposure ]
          [ default_node [ Profile.runner ~repository:"https://github.com/teaide/teaide-private" ~name:"teaide-runner" ] ]
      with
      | Ok site -> Site.write ~dir site
      | Error (`Site e) ->
          prerr_endline (Site.describe e);
          exit 1)
