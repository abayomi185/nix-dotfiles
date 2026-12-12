# Hourly: deploy each host below from the tip of main when its evaluated
# system differs from the live one. Builds here; a failed eval or build leaves
# the host as it was (see `journalctl -u auto-deploy`).
#
# This host's SSH host key is the client identity: a read-only deploy key on
# nix-secrets, and a root key on each target, limited to this host's address.
{
  config,
  lib,
  pkgs,
  ...
}: let
  repo = "abayomi185/nix-dotfiles";
  key = "/etc/ssh/ssh_host_ed25519_key";
  # nixosConfigurations name -> SSH target.
  hosts = {
    home-assistant = "home.internal.yomitosh.media";
  };
in {
  programs.ssh.knownHosts = {
    "github.com".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    "home.internal.yomitosh.media".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICssEuoPDRezYb2kxW0jkfLyTO5GbozmMBPgy5RGZozI";
  };

  systemd.services.auto-deploy = {
    description = "Deploy ${lib.concatStringsSep ", " (lib.attrNames hosts)} from ${repo} main";
    startAt = "hourly";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [config.nix.package pkgs.git pkgs.nixos-rebuild pkgs.openssh];
    environment = {
      # nix-secrets is git+ssh; targets take this key for root.
      GIT_SSH_COMMAND = "ssh -i ${key}";
      NIX_SSHOPTS = "-i ${key}";
      # Builds go through the daemon, under its limits (configuration.nix).
      NIX_REMOTE = "daemon";
    };
    serviceConfig = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
    };
    script = ''
      # Pin one commit so eval and switch agree.
      rev=$(git ls-remote https://github.com/${repo} refs/heads/main | cut -f1)
      [ -n "$rev" ]
      flake=github:${repo}/$rev
      status=0
      ${lib.concatStrings (lib.mapAttrsToList (name: target: ''
          if ! want=$(nix eval --raw "$flake#nixosConfigurations.${name}.config.system.build.toplevel.outPath") \
            || ! have=$(ssh -i ${key} root@${target} readlink -f /run/current-system); then
            echo "${name}: eval or ssh failed"
            status=1
          elif [ "$want" = "$have" ]; then
            echo "${name}: up to date at $rev"
          else
            echo "${name}: $have -> $want ($rev)"
            nixos-rebuild switch --flake "$flake#${name}" --target-host root@${target} || status=1
          fi
        '')
        hosts)}
      exit $status
    '';
  };
}
