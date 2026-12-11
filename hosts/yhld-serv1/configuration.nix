{
  inputs,
  pkgs,
  ...
}: let
  authorizedKeys = import ../shared/authorized-keys.nix {inherit inputs;};
in {
  # ── Boot ────────────────────────────────────────────────────────────────
  # Firmware NVRAM is never written, so rebuilds and installs leave the boot
  # order alone (set it with efibootmgr). The firmware also finds the
  # EFI/BOOT/BOOTX64.EFI fallback loader systemd-boot installs.
  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = false;
    # Long enough to pick an older generation over the IPMI console.
    timeout = 30;
  };
  # acpi_enforce_resources=lax: carried over from Proxmox (sensor access).
  boot.kernelParams = ["amd_pstate=active" "acpi_enforce_resources=lax"];

  # ── Nix ─────────────────────────────────────────────────────────────────
  nix.settings = {
    auto-optimise-store = true;
    experimental-features = ["nix-command" "flakes"];
    # Test suites fan out to `cores` workers: 64 by default, ~40G of pytest.
    cores = 16;
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  # The only Linux builder: also emulated aarch64 (Raspberry Pi images).
  boot.binfmt.emulatedSystems = ["aarch64-linux"];
  # Builds only take what the guests leave.
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";
  # root builds in its own session by default (`--build-host root@`): send it
  # through the daemon, so the limits here apply.
  environment.variables.NIX_REMOTE = "daemon";
  # Guests (84G) and ARC (8G) leave ~30G of 125G: a build that outgrows its
  # share dies in its own cgroup, before the kernel picks a guest instead.
  systemd.services.nix-daemon.serviceConfig.MemoryMax = "24G";

  # ── Host ────────────────────────────────────────────────────────────────
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";

  systemd.services.cpu-tuning = {
    description = "CPU governor and energy performance preference";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for policy in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -e "$policy/energy_performance_preference" ] || continue
        echo powersave > "$policy/scaling_governor"
        echo balance_power > "$policy/energy_performance_preference"
      done
    '';
  };

  # ── Administration ──────────────────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };
  users.users.root.openssh.authorizedKeys.keys = authorizedKeys;
  # Console passwords are set by hand (see README).
  users.users.yom = {
    isNormalUser = true;
    uid = 1000;
    extraGroups = ["wheel" "incus-admin"];
    openssh.authorizedKeys.keys = authorizedKeys;
  };
  # Key-only logins, so there is no password to ask for.
  security.sudo.wheelNeedsPassword = false;

  environment.systemPackages = with pkgs; [
    efibootmgr
    git
    ipmitool
    lm_sensors
    nvme-cli
    pciutils
    smartmontools
    usbutils
  ];

  system.stateVersion = "26.05";
}
