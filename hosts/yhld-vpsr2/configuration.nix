# YHLD-VPSR2 — Hetzner Cloud CX33 (x86_64) work k3s node.
{
  inputs,
  modulesPath,
  pkgs,
  ...
}: {
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk-config.nix
    ./wireguard.nix
    ./k3s.nix
  ];

  # ── Boot ───────────────────────────────────────────────────────────────
  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  boot.kernelParams = ["console=ttyS0,115200n8" "console=tty1"];

  # ── System ─────────────────────────────────────────────────────────────
  networking.hostName = "yhld-vpsr2";
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";
  system.stateVersion = "26.05";

  services.qemuGuest.enable = true;

  # Keep journal bounded so logs never fill the root disk and disrupt k3s.
  services.journald.settings.Journal = {
    SystemMaxUse = "500M";
    SystemKeepFree = "2G";
  };

  # ── Nix ────────────────────────────────────────────────────────────────
  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  # ── Secrets ────────────────────────────────────────────────────────────
  sops = {
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    defaultSopsFile = "${inputs.nix-secrets}/hosts/yhld-vpsr2/default.enc.yaml";
  };

  zramSwap.enable = true;

  # ── Networking ─────────────────────────────────────────────────────────
  networking.useDHCP = true;

  boot.kernelModules = ["tcp_bbr"];
  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
  };

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      22
      80 # public HTTP for in-cluster Traefik
      443 # public HTTPS for in-cluster Traefik
    ];
    # k3s agent traffic stays on WireGuard; promoting to a k3s server later
    # also needs TCP 6443 and 2379-2380 on wg0.
    interfaces.wg0 = {
      allowedTCPPorts = [10250];
      allowedUDPPorts = [8472];
    };
  };

  programs.zsh.enable = true;

  # ── Access ─────────────────────────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  users.users.root.openssh.authorizedKeys.keys = import ../shared/authorized-keys.nix {inherit inputs;};
  users.users.cloud = {
    isNormalUser = true;
    description = "cloud";
    shell = pkgs.zsh;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = import ../shared/authorized-keys.nix {inherit inputs;};
  };
  security.sudo.wheelNeedsPassword = false;

  # ── Packages ───────────────────────────────────────────────────────────
  environment.systemPackages = with pkgs; [
    btop
    curl
    dnsutils
    gitMinimal
    htop
    neovim
    tcpdump
    traceroute
  ];
}
