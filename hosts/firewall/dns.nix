# DNS configuration: Unbound (recursive resolver) + Dnsmasq (local authority) + Blocky (ad blocking)
#
# Architecture:
#   Guest → unbound-guest → Blocky only
#   Other clients → Unbound (port 53) → internal.yomitosh.media? → Dnsmasq:53053
#                               → cluster/local zones?      → Unbound local-data
#                               → everything else?          → Blocky:5354 → upstream
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
  # A separate cache and upstream path keep even public CNAMEs from
  # resolving through the private DHCP authority or cached LAN answers.
  guestConfig = pkgs.writeTextFile {
    name = "unbound-guest.conf";
    checkPhase = ''
      ${config.services.unbound.package}/bin/unbound-checkconf "$out"
    '';
    text = ''
      server:
        interface: 10.1.20.1
        ip-freebind: yes
        access-control: 0.0.0.0/0 refuse
        access-control: 10.1.20.0/24 allow
        username: ""
        chroot: ""
        directory: "/"
        pidfile: ""
        use-syslog: no
        hide-identity: yes
        hide-version: yes
        do-not-query-localhost: no
        local-zone: "internal.yomitosh.media." always_nxdomain
        local-zone: "local.yomitosh.media." always_nxdomain
        local-zone: "10.in-addr.arpa." always_nxdomain
        ${lib.concatMapStringsSep "\n" (net: "private-address: ${net}") config.services.unbound.settings.server.private-address}
      forward-zone:
        name: "."
        forward-addr: 127.0.0.1@5354
        forward-first: no
    '';
  };
in {
  systemd.services.unbound-guest = {
    description = "Guest DNS via Blocky";
    wantedBy = ["multi-user.target"];
    after = ["network.target" "unbound.service" "blocky.service"];
    serviceConfig = {
      Type = "notify";
      NotifyAccess = "main";
      RestartSec = "5s";
      DynamicUser = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      LockPersonality = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK"];
      AmbientCapabilities = ["CAP_NET_BIND_SERVICE"];
      CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE"];
      ExecStart = "${config.services.unbound.package}/bin/unbound -d -p -c ${guestConfig}";
      Restart = "on-failure";
    };
  };

  # ── Unbound: Recursive DNS resolver on port 53 ─────────────────────────
  services.unbound = {
    enable = true;
    settings = {
      server = {
        # Keep the guest gateway separate. Add new trusted gateways here and to the ACL.
        interface = [
          "127.0.0.1"
          "::1"
          "10.1.1.1"
          "10.1.5.1"
          "10.1.10.1"
          "10.1.50.1"
          wg.peers.firewall.address
        ];
        port = 53;

        # Guest sources must never use this resolver
        access-control = [
          "127.0.0.0/8 allow"
          "10.1.1.0/24 allow"
          "10.1.5.0/24 allow"
          "10.1.10.0/24 allow"
          "10.1.50.0/24 allow"
          "10.13.13.0/24 allow"
          "::1/128 allow"
        ];

        # Unbound's compiled-in default blocks queries to localhost
        # (do-not-query-localhost: yes), which silently breaks forwarding to
        # dnsmasq on 127.0.0.1:53053. Allow it so the split-DNS forward works.
        do-not-query-localhost = false;

        # Privacy and security
        hide-identity = true;
        hide-version = true;
        aggressive-nsec = true;

        # Private addresses (matching OPNsense Unbound config)
        private-address = [
          "0.0.0.0/8"
          "10.0.0.0/8"
          "100.64.0.0/10"
          "169.254.0.0/16"
          "172.16.0.0/12"
          "192.0.2.0/24"
          "192.168.0.0/16"
          "198.18.0.0/15"
          "198.51.100.0/24"
          "203.0.113.0/24"
          "233.252.0.0/24"
          "::1/128"
          "2001:db8::/32"
          "fc00::/8"
          "fd00::/8"
          "fe80::/10"
        ];

        # Allow private addresses in responses for local domains
        private-domain = [
          "internal.yomitosh.media"
          "local.yomitosh.media"
          "cluster.internal.yomitosh.media"
        ];

        # Insecure domains (no DNSSEC validation for local)
        domain-insecure = [
          "internal.yomitosh.media"
          "local.yomitosh.media"
          "cluster.internal.yomitosh.media"
        ];

        # Local zone: transparent (pass through to forwarding if no local data)
        local-zone = [
          ''"cluster.internal.yomitosh.media." transparent''
          ''"local.yomitosh.media." redirect''
        ];

        # ── Host overrides (from OPNsense Unbound host entries) ────────
        local-data = [
          ''"knode1.cluster.internal.yomitosh.media. IN A 10.0.7.41"''
          ''"knode2.cluster.internal.yomitosh.media. IN A 10.0.7.42"''
          ''"knode3.cluster.internal.yomitosh.media. IN A 10.0.7.43"''
          ''"knode6.cluster.internal.yomitosh.media. IN A 10.0.7.46"''
          ''"network-share.cluster.internal.yomitosh.media. IN A 10.0.7.202"''
          # Wildcard for *.local.yomitosh.media -> in-cluster Traefik (MetalLB VIP)
          ''"local.yomitosh.media. IN A 10.1.5.96"''
          # Override /etc/hosts loopback mapping so clients resolve the real IP.
          ''"firewall.internal.yomitosh.media. IN A 10.1.10.1"''
        ];
      };

      # ── Remote control socket for prometheus-unbound-exporter ──────────
      # The exporter connects via tcp://127.0.0.1:8953 to read stats.
      # control-enable = false by default (hardened); enable explicitly.
      remote-control = {
        control-enable = true;
      };

      # ── Forward zones ─────────────────────────────────────────────────
      # More-specific zones are tried first. Local zones → Dnsmasq;
      # catch-all (".") → Blocky (ad filtering before upstream recursion).
      forward-zone = [
        # Local DNS authority — DHCP hostnames, host-record entries.
        {
          name = "internal.yomitosh.media.";
          forward-addr = "127.0.0.1@53053";
          forward-first = "yes";
        }
        {
          name = "10.1.10.in-addr.arpa.";
          forward-addr = "127.0.0.1@53053";
        }
        {
          name = "50.1.10.in-addr.arpa.";
          forward-addr = "127.0.0.1@53053";
        }
        {
          name = "1.1.10.in-addr.arpa.";
          forward-addr = "127.0.0.1@53053";
        }
        {
          name = "5.1.10.in-addr.arpa.";
          forward-addr = "127.0.0.1@53053";
        }
        # Blocky ad blocker — filters all external DNS before upstream.
        # DNSSEC validation (Blocky strips DNSSEC signatures).
        {
          name = ".";
          forward-addr = "127.0.0.1@5354";
          forward-first = "yes";
        }
      ];
    };
  };
}
