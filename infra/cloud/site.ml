open Puppetx

module Profile = struct
  let cloud ~certificates ~operators:(operator, operators) ~telemetry =
    let%klass cloud =
      let name = "teaide-cloud" in
      let loopback = {%host|127.0.0.1|} in
      let data = {%path|/var/lib/teaide-cloud|} in
      let database = Path.(data / "cloud.sqlite") in
      let backups = {%path|/var/backups/teaide-cloud|} in
      let settings = {%path|/etc/teaide-cloud|} in
      let config_path = Path.(settings / "config.json") in
      let partial = Path.(backups / "partial.sqlite") in
      let backup_path = {%path|/usr/local/sbin/teaide-cloud-backup|} in
      let landing = {%path|/var/www/teaide|} in
      let app = {%path|/var/www/teaide-app|} in
      let admins = group "admins" in
      let account =
        user name ~account:`System ~home:data ~managehome:`Unmanaged ~shell:{%path|/usr/sbin/nologin|}
      in
      let owned path = file path ~ensure:`Directory ~mode:{%mode|rwx------|} ~owner:name ~group:name ~require:[ account ] in
      let data_dir = owned data in
      let config = Placed.file ~owner:account config_path in
      let otlp, otlp_flag, subscribed =
        match telemetry with
        | `No_telemetry -> (Resources.[], [], Deps.[ data_dir; config ])
        | `Otlp_settings ->
            let path = Path.(settings / "telemetry.env") in
            let placed = Placed.file ~owner:account path in
            (Resources.[ placed ], [ "--telemetry"; Path.to_string path ], Deps.[ data_dir; config; placed ])
      in
      Resources.concat
        [
          [
            packages [ "ca-certificates"; "libev4t64"; "libcurl4t64"; "libssl3t64"; "libsqlite3-0"; "sqlite3" ];
            admins;
            Admins.accounts ~group:admins [ ("ubuntu", operator :: operators) ];
            Ssh.server ~allow_groups:[ admins ] ();
            Kernel.hardened;
            Time.sync ();
            Upgrades.unattended ();
            package "iptables-persistent" ~ensure:`Purged;
            package "netfilter-persistent" ~ensure:`Purged;
            package "rsync";
            exec "oracle reject rule" ~provider:`Shell
              ~command:"/usr/sbin/iptables -D INPUT -j REJECT --reject-with icmp-host-prohibited"
              ~guard:(`Onlyif "/usr/sbin/iptables -C INPUT -j REJECT --reject-with icmp-host-prohibited");
            Firewall.ufw [ `Tcp 22; `Tcp 80; `Tcp 443 ];
            exec "swap file" ~provider:`Shell
              ~command:"/usr/bin/fallocate -l 2G /swapfile && /usr/bin/chmod 600 /swapfile && /usr/sbin/mkswap /swapfile && /usr/sbin/swapon /swapfile"
              ~guard:(`Creates {%path|/swapfile|});
            exec "swap at boot" ~provider:`Shell ~command:"/usr/bin/printf '/swapfile none swap sw 0 0\\n' >> /etc/fstab"
              ~guard:(`Unless "/usr/bin/grep -q '^/swapfile ' /etc/fstab");
            account;
            data_dir;
            owned backups;
            file settings ~ensure:`Directory ~mode:{%mode|rwxr-x---|} ~owner:"root" ~group:name ~require:[ account ];
            config;
          ];
          otlp;
          [
            Systemd.service name ~description:"TeaIDE cloud: accounts, devices, presence and an end-to-end encrypted relay"
              ~user:account
              ~command:
                ([
                   "/usr/local/bin/teaide-cloud";
                   "--interface";
                   Host.to_string loopback;
                   "--port";
                   string_of_int Release.cloud_port;
                   "--db";
                   Path.to_string database;
                   "--config";
                   Path.to_string config_path;
                   "--base-url";
                   Release.cloud_origin;
                   "--app-origin";
                   Release.app_origin;
                ]
                @ otlp_flag)
              ~writable:[ data ] ~subscribe:subscribed;
            file {%path|/var/www|} ~ensure:`Directory ~mode:{%mode|rwxr-xr-x|} ~owner:"root" ~group:"root";
            file landing ~ensure:`Directory ~mode:{%mode|rwxr-xr-x|} ~owner:"root" ~group:"root";
            file app ~ensure:`Directory ~mode:{%mode|rwxr-xr-x|} ~owner:"root" ~group:"root";
            Caddy.server
              [
                Caddy.site ~certificates
                  ~headers:[ `No_sniff; `No_framing; `Strict_referrer; `Strict_transport 31536000 ]
                  (Host.v Release.cloud_host)
                  (`Proxy (loopback, Release.cloud_port));
                Caddy.site ~certificates
                  ~headers:[ `No_sniff; `No_framing; `Strict_referrer; `Strict_transport 31536000 ]
                  (Host.v Release.domain) (`Files landing);
                Caddy.site ~certificates
                  ~headers:[ `No_sniff; `No_framing; `Strict_referrer; `Strict_transport 31536000 ]
                  (Host.v Release.app_host) (`Files app);
              ];
            file backup_path ~mode:{%mode|rwxr-xr-x|} ~owner:"root" ~group:"root"
              ~ensure:
                (`Content
                   (Printf.sprintf
                      "#!/bin/sh\n\
                       set -eu\n\
                       /usr/bin/sqlite3 %s \".backup '%s'\"\n\
                       mv %s \"%s/cloud-$(date +%%a).sqlite\"\n"
                      (Path.to_string database) (Path.to_string partial) (Path.to_string partial)
                      (Path.to_string backups)));
            Systemd.timer (name ^ "-backup") ~description:"TeaIDE cloud: a copy of the database for each day of the week"
              ~user:account ~command:[ Path.to_string backup_path ] ~calendar:{%calendar|daily|} ~writable:[ data; backups ]
              ~randomized_delay_seconds:1800;
          ];
        ]
    in
    cloud
end

let () =
  let usage =
    "site OUT --operator-key FILE [--internal-ca] [--telemetry]: writes the cloud machine's Puppet to OUT (docs/dev.md); \
     FILE holds the ubuntu account's SSH public keys, one per line"
  in
  let out = ref None and key = ref None and certificates = ref `Acme and telemetry = ref `No_telemetry in
  Arg.parse
    [
      ("--operator-key", Arg.String (fun path -> key := Some path), "FILE  the SSH public keys of the ubuntu account");
      ( "--internal-ca",
        Arg.Unit (fun () -> certificates := `Internal),
        " Caddy's own CA instead of ACME, for a test machine without a public name" );
      ( "--telemetry",
        Arg.Unit (fun () -> telemetry := `Otlp_settings),
        " the server exports OTLP with the settings in /etc/teaide-cloud/telemetry.env, placed by hand (docs/observability.md)" );
    ]
    (fun dir -> out := Some dir)
    usage;
  let operators path =
    let operator line =
      match String.split_on_char ' ' line with
      | "ssh-ed25519" :: data :: comment -> Ok (`Ed25519 data, String.concat " " comment)
      | "ecdsa-sha2-nistp256" :: data :: comment -> Ok (`Ecdsa data, String.concat " " comment)
      | "ssh-rsa" :: data :: comment -> Ok (`Rsa data, String.concat " " comment)
      | _ -> Error (`Operator_key (path, line))
    in
    let lines =
      In_channel.with_open_bin path In_channel.input_all
      |> String.split_on_char '\n' |> List.map String.trim
      |> List.filter (fun line -> line <> "" && line.[0] <> '#')
    in
    Result.bind
      (List.fold_right
         (fun line parsed -> Result.bind parsed (fun keys -> Result.map (fun key -> key :: keys) (operator line)))
         lines (Ok []))
      (function [] -> Error (`No_operator_key path) | first :: rest -> Ok (first, rest))
  in
  match (!out, Option.map operators !key) with
  | Some dir, Some (Ok operators) -> (
      match Site.make [ default_node [ Profile.cloud ~certificates:!certificates ~operators ~telemetry:!telemetry ] ] with
      | Ok site -> Site.write ~dir site
      | Error (`Site e) ->
          prerr_endline (Site.describe e);
          exit 1)
  | Some _, Some (Error (`Operator_key (path, line))) ->
      prerr_endline
        ("site: a line of " ^ path ^ " is not an ssh-ed25519, ecdsa-sha2-nistp256 or ssh-rsa public key: " ^ line);
      exit 2
  | Some _, Some (Error (`No_operator_key path)) ->
      prerr_endline ("site: " ^ path ^ " holds no SSH public key");
      exit 2
  | None, _ | _, None ->
      prerr_endline usage;
      exit 2
