# NixOS router VM — main configuration (migrated from OPNsense).
{
  inputs,
  pkgs,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./disko-config.nix
    ./networking.nix
    ./nftables.nix
    ./shaping.nix
    ./dns.nix
    ./blocky.nix
    ./dhcp.nix
    ./wireguard.nix
    ./prometheus.nix
    ./unifi-os-server.nix
    ./services.nix
    inputs.unifi-os-server.nixosModules.unifi-os-server
  ];

  # ── Nix ──────────────────────────────────────────────────────────────────
  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      auto-optimise-store = true;
      # Deploys build on this 24G disk; GC mid-build when free space runs low.
      min-free = 1024 * 1024 * 1024;
      max-free = 4 * 1024 * 1024 * 1024;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  # Journal grew to 2.2G unbounded on the 24G root disk.
  services.journald.settings.Journal.SystemMaxUse = "1G";

  # ── Boot ───────────────────────────────────────────────────────────────
  # UEFI grub, matching the other Proxmox VMs (knodes). The VM must use OVMF.
  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  # Serial console for `qm terminal` / Proxmox console access.
  boot.kernelParams = ["console=ttyS0,115200n8" "console=tty1"];

  # ── System ─────────────────────────────────────────────────────────────
  system.stateVersion = "25.11";
  time.timeZone = "Etc/UTC";
  i18n.defaultLocale = "en_US.UTF-8";

  # ── Network Sysctl ──────────────────────────────────────────────────────
  # rp_filter is anti-spoofing for end hosts. On a router the reply path is
  # naturally asymmetric (request in on vlan-infra, reply out the same interface
  # but sourced from a different local IP like br-main's 10.1.10.1). Strict
  # rp_filter drops those replies — breaks UDP DNS from LAN clients. Input
  # filtering is handled by nftables (see ./nftables.nix), so rp_filter is
  # redundant here.
  boot.kernel.sysctl = {
    "net.ipv4.conf.default.rp_filter" = 0;
    "net.ipv4.conf.all.rp_filter" = 0;
  };

  # Keep transient UniFi allocations from stalling the routing plane.
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 1024;
    }
  ];
  boot.kernel.sysctl."vm.swappiness" = 10;

  # ── Secrets (sops, decrypted with the host SSH key) ────────────────────
  sops = {
    age.sshKeyPaths = ["/root/.ssh/id_ed25519"];
    defaultSopsFile = "${inputs.nix-secrets}/hosts/firewall/default.enc.yaml";
  };

  # ── Packages ───────────────────────────────────────────────────────────
  environment.systemPackages = with pkgs; [
    neovim
    htop
    tcpdump
    nftables
    ethtool
    conntrack-tools
    wireguard-tools
    dnsutils
    traceroute
    iperf3
  ];

  # ── Users ──────────────────────────────────────────────────────────────
  users.users.yom = {
    isNormalUser = true;
    description = "Yomi";
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys =
      ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJUFAxoqI9FZ1z4X+CVoyqwzdeYj/7uqI19U/hNiVQ41"]
      ++ import ../shared/authorized-keys.nix {inherit inputs;};
  };
  users.users.root.openssh.authorizedKeys.keys = import ../shared/authorized-keys.nix {inherit inputs;};

  # Admin convenience; SSH access is already key-only (see services.nix).
  security.sudo.wheelNeedsPassword = false;

  programs.bash.interactiveShellInit = ''
    alias fw-status="nft list ruleset"
    alias fw-connections="conntrack -L"
    alias dhcp-leases="cat /var/lib/dnsmasq/dnsmasq.leases"
  '';
}
