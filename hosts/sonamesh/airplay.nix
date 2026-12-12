# AirPlay 2 receiver in a container on its own NIC (eth1). NQPTP needs UDP
# 319/320 to itself, and the AES67 ptp4l already holds them on eth0. Audio goes
# to the host PipeWire through its socket.
{config, ...}: let
  sinkName = "sonamesh.airplay";
  # The lingering sonamesh user (configuration.nix) owns PipeWire.
  uid = 1000;
  runtimeDir = "/run/user/${toString uid}";
in {
  networking.dhcpcd.denyInterfaces = ["eth1"];

  # Map stereo to the same physical pair as the SonaMesh playback routes.
  services.pipewire.extraConfig.pipewire."20-airplay" = {
    "context.modules" = [
      {
        name = "libpipewire-module-loopback";
        args = {
          "node.description" = "SonaMesh AirPlay stereo";
          "capture.props" = {
            "node.name" = sinkName;
            "media.class" = "Audio/Sink";
            "audio.position" = ["FL" "FR"];
            "priority.session" = 1;
          };
          "playback.props" = {
            "node.name" = "sonamesh.airplay.output";
            "audio.position" = ["AUX0" "AUX1"];
            "target.object" = config.services.sonamesh.pipewire.outputNode;
            "stream.dont-remix" = true;
            "node.passive" = true;
          };
        };
      }
    ];
  };

  systemd.services."container@airplay" = {
    requires = ["user-runtime-dir@${toString uid}.service"];
    after = ["user-runtime-dir@${toString uid}.service"];
  };

  containers.airplay = {
    autoStart = true;
    privateNetwork = true;
    interfaces = ["eth1"];
    bindMounts.${runtimeDir} = {
      hostPath = runtimeDir;
      isReadOnly = false;
    };

    config = {pkgs, ...}: {
      networking = {
        interfaces.eth1.useDHCP = true;
        # Only the AirPlay services listen here, and AirPlay 2 opens dynamic
        # TCP and UDP ports.
        firewall.enable = false;
      };

      # IPv6 adverts break AirPlay 2 for clients on other subnets.
      services.avahi.settings.server.use-ipv6 = false;

      systemd.services.nqptp = {
        description = "NQPTP timing for AirPlay 2";
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          ExecStart = "${pkgs.nqptp}/bin/nqptp";
          DynamicUser = true;
          AmbientCapabilities = ["CAP_NET_BIND_SERVICE"];
          Restart = "always";
        };
      };

      services.shairport-sync = {
        enable = true;
        package = pkgs.shairport-sync-airplay2;
        user = "sonamesh";
        group = "users";
        settings = {
          general = {
            name = "SonaMesh Speakers";
            output_backend = "pipewire";
            mdns_backend = "avahi";
          };
          pipewire = {
            application_name = "SonaMesh AirPlay";
            node_name = "sonamesh.airplay.receiver";
            sink_target = sinkName;
          };
        };
      };
      # Same uid as the host owner of the PipeWire socket.
      users.users.sonamesh.uid = uid;
      systemd.services.shairport-sync = {
        wants = ["nqptp.service"];
        after = ["nqptp.service"];
        environment.XDG_RUNTIME_DIR = runtimeDir;
      };

      system.stateVersion = "26.05";
    };
  };
}
