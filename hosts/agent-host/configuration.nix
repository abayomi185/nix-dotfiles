# Runs coding agents, driven remotely. The VM is the sandbox: see README.md for
# what the agents can and cannot reach.
{
  inputs,
  modulesPath,
  outputs,
  pkgs,
  ...
}: let
  authorizedKeys = import ../shared/authorized-keys.nix {inherit inputs;};
in {
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
    ../shared/incus-guest.nix
  ];

  # ── Boot ──────────────────────────────────────────────────────────────
  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  # Installed from a disk image (README.md), as large as the disk in
  # hosts/yhld-serv1/instances.nix: disko cannot grow it later.
  disko.devices.disk.main.imageSize = "128G";

  # ── System ────────────────────────────────────────────────────────────
  networking = {
    hostName = "agent-host";
    domain = "internal.yomitosh.media";
    useDHCP = true;
  };
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";
  system.stateVersion = "26.11";

  # ── Nix ───────────────────────────────────────────────────────────────
  nixpkgs = {
    config.allowUnfree = true;
    overlays = [outputs.overlays.unstable-packages];
  };
  nix.settings.experimental-features = ["nix-command" "flakes"];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # ── Access ────────────────────────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };
  users.users.root.openssh.authorizedKeys.keys = authorizedKeys;

  # Agents run as this user. NOTE: keep it out of `wheel` and `docker`. The NAS
  # trusts its NFS clients by address, and root here could take one of theirs.
  users.users.yomi = {
    isNormalUser = true;
    shell = pkgs.zsh;
    # User services (the agent server) run without a login session.
    linger = true;
    openssh.authorizedKeys.keys = authorizedKeys;
  };
  programs.zsh.enable = true;

  # ── Agent tooling ─────────────────────────────────────────────────────
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
  };
  # The agent server and the tools agents download are generic Linux binaries.
  programs.nix-ld.enable = true;
  environment.localBinInPath = true;
}
