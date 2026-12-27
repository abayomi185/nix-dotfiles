# DHCP + local DNS authority — Dnsmasq.
#
# Dnsmasq answers DNS on :53053 (Unbound forwards the local zones here, see
# dns.nix) and serves DHCP for every LAN. DHCP reservations double as static
# DNS records: each `mac,host,ip` makes `host.internal.yomitosh.media` resolve
# to `ip` regardless of lease state — this is what k3s' serverAddr
# (`knodeN.internal.yomitosh.media:6443`) depends on.
#
# Migrated from OPNsense Dnsmasq configuration.
{...}: {
  services.dnsmasq = {
    enable = true;
    settings = {
      # DNS on 53053 — Unbound owns :53 and forwards local zones to us.
      port = 53053;
      interface = ["br-native" "vlan-infra" "br-main" "vlan-guest" "br-iot"];

      # Self-contained local authority: never read /etc/resolv.conf, never
      # forward upstream (Unbound handles recursion).
      no-resolv = true;
      local = "/internal.yomitosh.media/";
      domain = "internal.yomitosh.media";
      expand-hosts = true;
      dhcp-authoritative = true;

      # ── DHCP ranges (per LAN) ──────────────────────────────────────────
      dhcp-range = [
        "interface:br-native,10.1.1.100,10.1.1.250,255.255.255.0,4h" # Native
        "interface:vlan-infra,10.1.5.100,10.1.5.250,255.255.255.0,4h" # Infra
        "interface:br-main,10.1.10.100,10.1.10.250,255.255.255.0,4h" # Main
        "interface:vlan-guest,10.1.20.100,10.1.20.250,255.255.255.0,4h" # Guest
        "interface:br-iot,10.1.50.100,10.1.50.250,255.255.255.0,6h" # IoT
      ];

      # ── Per-LAN gateway + DNS (this firewall) ──────────────────────────
      dhcp-option = [
        "interface:br-native,option:router,10.1.1.1"
        "interface:br-native,option:dns-server,10.1.1.1"
        "interface:vlan-infra,option:router,10.1.5.1"
        "interface:vlan-infra,option:dns-server,10.1.5.1"
        "interface:br-main,option:router,10.1.10.1"
        "interface:br-main,option:dns-server,10.1.10.1"
        "interface:vlan-guest,option:router,10.1.20.1"
        "interface:vlan-guest,option:dns-server,10.1.20.1"
        "interface:br-iot,option:router,10.1.50.1"
        "interface:br-iot,option:dns-server,10.1.50.1"

        # UniFi L3 adoption: firewall-hosted controller 10.1.5.1 encoded as
        # type, length, then IPv4.
        "43,01:04:0a:01:05:01"
      ];

      # ── Static reservations (mac,host,ip) — from OPNsense ──────────────
      dhcp-host = [
        # Infrastructure / VLAN 5 (10.1.5.0/24)
        "d0:21:f9:4b:f6:ea,yhld-swch2,10.1.5.20"
        "d0:21:f9:b1:8e:74,yhld-acpt2,10.1.5.30"
        "bc:24:11:24:10:3b,knode1,10.1.5.71"
        "bc:24:11:34:e2:12,knode2,10.1.5.72"
        "bc:24:11:3b:26:f1,knode3,10.1.5.73"
        "bc:24:11:8b:0c:40,knode4,10.1.5.74"
        "bc:24:11:76:ba:30,knode6,10.1.5.76"
        "bc:24:11:49:c2:ee,video-recorder,10.1.5.105"
        "bc:24:11:a6:e7:01,agent-host,10.1.5.112" # Incus drops any other address (hosts/yhld-serv1/instances.nix)
        "ba:63:03:3d:db:ed,network-share,10.1.5.124" # Keeps .124 out of the pool; yhld-serv1 holds it statically
        # IoT / VLAN 50 (10.1.50.0/24)
        "80:9d:65:5e:3a:34,x2d,10.1.50.114" # Static name: device has no friendly hostname
      ];

      # ── Static DNS records (no DHCP lease needed) ─────────────────────
      "host-record" = [
        "firewall.internal.yomitosh.media,10.1.10.1"
        "pve-firewall.internal.yomitosh.media,10.1.5.11"
        "pve.internal.yomitosh.media,10.1.5.12"
        "yhld-serv1.internal.yomitosh.media,10.1.5.12"
        "network-share.internal.yomitosh.media,10.1.5.124" # NAS on yhld-serv1 (static, no lease)
        "yhld-vpsr1.internal.yomitosh.media,10.13.13.1"
      ];

      no-hosts = false;
      quiet-dhcp = true;
    };
  };
}
