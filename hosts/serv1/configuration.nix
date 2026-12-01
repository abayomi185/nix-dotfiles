{
  inputs,
  lib,
  pkgs,
  ...
}: let
  authorizedKeys = import ../shared/authorized-keys.nix {inherit inputs;};
in {
  # ── Boot ────────────────────────────────────────────────────────────────
  # Firmware NVRAM is left alone unless the installed system says otherwise
  # (./default.nix); systemd-boot also installs the EFI/BOOT/BOOTX64.EFI
  # fallback loader.
  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = lib.mkDefault false;
  };
  boot.kernelParams = ["amd_pstate=active" "kvm.ignore_msrs=1"];

  # ── Nix ─────────────────────────────────────────────────────────────────
  nix.settings = {
    auto-optimise-store = true;
    experimental-features = ["nix-command" "flakes"];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # ── Host ────────────────────────────────────────────────────────────────
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";

  # Replaces the root crontab @reboot line on Proxmox.
  # TODO(D6): the homelab doc says EPP `power`; the live host runs `balance_power`.
  systemd.services.cpu-tuning = {
    description = "CPU governor and energy performance preference";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for policy in /sys/devices/system/cpu/cpufreq/policy*; do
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
