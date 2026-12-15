# Iris, the Home Assistant voice satellite: its replies play here over the
# network, and the other SonaMesh streams duck while it listens and speaks.
{pkgs, ...}: let
  # The lingering sonamesh user (configuration.nix) owns PipeWire.
  uid = "1000";
  runtimeDir = "/run/user/${uid}";
  duckPort = 8099;

  # Lowers every playback stream except Iris's own and the AirPlay loopback
  # (which carries no audio of its own), and restores the saved volumes.
  duck = pkgs.writeShellApplication {
    name = "sonamesh-duck";
    runtimeInputs = with pkgs; [gawk jq pipewire wireplumber];
    text = ''
      state=$XDG_RUNTIME_DIR/sonamesh-duck
      case $1 in
        duck)
          [ -e "$state" ] && exit 0
          touch "$state"
          pw-dump | jq -r '.[] | .info.props as $p
            | select($p["media.class"] == "Stream/Output/Audio")
            | select($p["node.name"] != "sonamesh.airplay.output")
            | select($p["application.name"] != "Music Player Daemon")
            | .id' | while read -r id; do
            # Skip streams that end between pw-dump and here.
            volume=$(wpctl get-volume "$id" | awk '{print $2}') || continue
            [ -n "$volume" ] || continue
            echo "$id $volume" >>"$state"
            wpctl set-volume "$id" "$(awk -v v="$volume" 'BEGIN {print v * 0.3}')"
          done
          ;;
        restore)
          [ -e "$state" ] || exit 0
          while read -r id volume; do
            wpctl set-volume "$id" "$volume" || true
          done <"$state"
          rm "$state"
          ;;
      esac
    '';
  };

  # One HTTP request per connection: POST /duck or POST /restore.
  duckHttp = pkgs.writeShellScript "sonamesh-duck-http" ''
    read -r _ path _
    while read -r line && [ "''${line%$'\r'}" ]; do :; done
    case $path in
      /duck | /restore)
        ${duck}/bin/sonamesh-duck "''${path#/}"
        printf 'HTTP/1.0 204 No Content\r\n\r\n'
        ;;
      *) printf 'HTTP/1.0 404 Not Found\r\n\r\n' ;;
    esac
  '';
in {
  # Home Assistant sends each reply's TTS URL here (`mpd` integration).
  services.mpd = {
    enable = true;
    user = "sonamesh";
    group = "users";
    openFirewall = true;
    settings = {
      bind_to_address = "any";
      audio_output = [
        {
          type = "pipewire";
          name = "Iris";
          # Stereo sink mapped to UMC1820 AUX0/AUX1 (airplay.nix).
          target = "sonamesh.airplay";
        }
      ];
    };
  };
  systemd.services.mpd = {
    requires = ["user@${uid}.service"];
    after = ["user@${uid}.service"];
    environment.XDG_RUNTIME_DIR = runtimeDir;
  };

  networking.firewall.allowedTCPPorts = [duckPort];
  systemd.user.sockets.sonamesh-duck = {
    wantedBy = ["sockets.target"];
    unitConfig.ConditionUser = "sonamesh";
    socketConfig = {
      ListenStream = duckPort;
      Accept = true;
    };
  };
  systemd.user.services."sonamesh-duck@" = {
    unitConfig.ConditionUser = "sonamesh";
    serviceConfig = {
      ExecStart = duckHttp;
      StandardInput = "socket";
      StandardError = "journal";
    };
  };
}
