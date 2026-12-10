# Additional services
# mDNS repeater, SSH, QEMU guest agent, NTP
{...}: {
  # ── QEMU Guest Agent (matching OPNsense os-qemu-guest-agent) ───────────
  services.qemuGuest.enable = true;

  # ── SSH ─────────────────────────────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
    # Firewall rules restrict SSH to Main and Infra (see nftables.nix).
  };

  # ── mDNS Repeater ──────────────────────────────────────────────────────
  # OPNsense had mdns-repeater between VLAN_MAIN and VLAN_PHY.
  # Avahi reflector mode achieves the same by reflecting mDNS across interfaces.
  services.avahi = {
    enable = true;
    # Publishing is disabled by default, so the firewall's own services stay hidden.
    settings = {
      reflector.enable-reflector = true;
      server.allow-interfaces = ["br-main" "vlan-infra" "br-iot"];
    };
  };

  # ── NTP ─────────────────────────────────────────────────────────────────
  # Use chrony for better drift handling on VMs
  services.chrony = {
    enable = true;
    servers = [
      "0.nixos.pool.ntp.org"
      "1.nixos.pool.ntp.org"
      "2.nixos.pool.ntp.org"
      "3.nixos.pool.ntp.org"
    ];
    # Allow NTP queries from LAN clients (IoT VLAN requests NTP from firewall)
    extraConfig = ''
      allow 10.1.0.0/16
    '';
  };
  # Disable default timesyncd since we use chrony
  services.timesyncd.enable = false;
}
