# Spotify Connect via Spotify's Soloist. librespot can no longer get audio
# keys (librespot-org/librespot#1649).
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  home = config.users.users.sonamesh.home;
  dir = "${home}/.cache/soloist-release";
  # Soloist may not be redistributed, and each build exits with code 10 ninety
  # days after it was built, so fetch the latest on every start.
  url = "https://soloist-builds.spotifycdn.com/soloist_release_x86_64.tar.gz";
  # A generic glibc binary: run it through the loader instead of nix-ld.
  # libpipewire is loaded at runtime.
  pipewire = config.services.pipewire.package;
  soloist = lib.escapeShellArgs [
    pkgs.stdenv.cc.bintools.dynamicLinker
    "--library-path"
    (lib.makeLibraryPath [pkgs.stdenv.cc.cc.lib pipewire])
    "${dir}/soloist"
  ];
  prepare = pkgs.writeShellApplication {
    name = "soloist-prepare";
    runtimeInputs = with pkgs; [curl gnutar gzip];
    text = ''
      mkdir -p ${dir}
      cd ${dir}
      # -z downloads only when the CDN copy is newer.
      if curl -fsSL --remove-on-error -z soloist.tar.gz -o soloist.tar.gz ${url}; then
        tar -xzf soloist.tar.gz soloist
      fi
      # Keeps the last build when the CDN is unreachable.
      test -x soloist
      ${soloist} setup-api-key < ${config.sops.secrets.soloist_api_key.path}
    '';
  };
in {
  sops = {
    defaultSopsFile = "${inputs.nix-secrets}/hosts/sonamesh/default.enc.yaml";
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    secrets.soloist_api_key.owner = "sonamesh";
  };

  # Soloist's Connect endpoint listens on a random ephemeral port.
  networking.firewall.allowedTCPPortRanges = [
    {
      from = 32768;
      to = 60999;
    }
  ];

  systemd.user.services.soloist = {
    description = "SonaMesh Spotify Connect receiver";
    wantedBy = ["default.target"];
    wants = ["pipewire.service" "wireplumber.service"];
    after = ["pipewire.service" "wireplumber.service"];
    unitConfig.ConditionUser = "sonamesh";
    # Soloist only looks for client.conf in FHS paths, else plays to a dummy
    # driver.
    environment.PIPEWIRE_CONFIG_DIR = "${pipewire}/share/pipewire";
    serviceConfig = {
      ExecStartPre = lib.getExe prepare;
      # Plays into the AirPlay stereo sink, which maps to UMC1820 AUX0/AUX1.
      ExecStart = "${soloist} --device-name 'SonaMesh Speakers' --audio-device sonamesh.airplay";
      Restart = "always";
      RestartSec = "3s";
    };
  };
}
