{pkgs, ...}: let
  # Advertise through the running Avahi daemon instead of a second mDNS responder.
  package = pkgs.librespot.override {withAvahi = true;};
  zeroconfPort = 5001;
in {
  services.avahi.settings.publish.disable-user-service-publishing = false;
  networking.firewall.allowedTCPPorts = [zeroconfPort];

  systemd.user.services.librespot = {
    description = "SonaMesh Spotify Connect receiver";
    wantedBy = ["default.target"];
    partOf = ["pipewire.service"];
    wants = ["pipewire-pulse.service" "wireplumber.service"];
    after = ["pipewire-pulse.service" "wireplumber.service"];
    unitConfig.ConditionUser = "sonamesh";
    serviceConfig = {
      Type = "simple";
      # Plays into the AirPlay stereo sink, which maps to UMC1820 AUX0/AUX1.
      ExecStart = builtins.concatStringsSep " " [
        "${package}/bin/librespot"
        "--name 'SonaMesh Speakers'"
        "--device-type speaker"
        "--bitrate 320"
        "--backend pulseaudio"
        "--device sonamesh.airplay"
        "--zeroconf-backend avahi"
        "--zeroconf-port ${toString zeroconfPort}"
        "--disable-audio-cache"
      ];
      Restart = "always";
      RestartSec = "3s";
    };
  };
}
