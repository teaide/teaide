open Puppetx

module Profile = struct
  let%klass cloud =
    let account =
      user "teaide-cloud" ~account:`System ~home:{%path|/var/lib/teaide-cloud|} ~managehome:`Unmanaged
        ~shell:{%path|/usr/sbin/nologin|}
    in
    let data =
      file {%path|/var/lib/teaide-cloud|} ~ensure:`Directory ~mode:{%mode|rwx------|} ~owner:"teaide-cloud"
        ~group:"teaide-cloud" ~require:[ account ]
    in
    [
      packages [ "ca-certificates"; "libsqlite3-0" ];
      Firewall.ufw [ `Tcp Release.cloud_port ];
      account;
      data;
      Systemd.service "teaide-cloud" ~description:"TeaIDE cloud v0: devices, presence and an end-to-end encrypted relay"
        ~user:account
        ~command:
          [
            "/usr/local/bin/teaide-cloud";
            "--interface";
            "0.0.0.0";
            "--port";
            string_of_int Release.cloud_port;
            "--db";
            "/var/lib/teaide-cloud/cloud.sqlite";
          ]
        ~writable:[ {%path|/var/lib/teaide-cloud|} ]
        ~listens:[ `Tcp Release.cloud_port ] ~subscribe:[ data ];
    ]
end

let () = Site.main [ default_node [ Profile.cloud ] ]
