# Pi 4 travel router — system config.
#
# Topology:
#   hotel WiFi → wlan-up (AWUS036ACS) ┐
#   hotel ethernet → eth0 ────────────┴→ Pi (NAT) → wlan-ap (onboard, 2.4 GHz AP) → devices
#                                         └→ wg-split / wg-full → YHLD-VPSR1 hub
#
# NetworkManager owns the uplinks and tunnels; Cockpit (https://travel-router)
# is the phone UI. hostapd + dnsmasq own the AP. See ./README.md.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
  me = wg.peers.travel-router;

  ap = {
    address = "172.31.250.1";
    prefixLength = 24;
    dhcpRange = "172.31.250.10,172.31.250.200,255.255.255.0,12h";
  };

  # Two NM profiles differing only in what goes through the tunnel. Each gets
  # its own interface so Cockpit shows both; they share a key and address, so
  # the dispatcher script below keeps only one up.
  mkWireguard = {
    id,
    interface,
    allowedIPs,
    autoconnect,
    extraIPv4 ? {},
  }: {
    connection = {
      inherit id;
      type = "wireguard";
      interface-name = interface;
      autoconnect = lib.boolToString autoconnect;
    };
    wireguard.private-key = "$WG_PRIVATE_KEY";
    "wireguard-peer.${wg.hub.publicKey}" = {
      inherit (wg.hub) endpoint;
      allowed-ips = allowedIPs;
      persistent-keepalive = "25";
    };
    ipv4 =
      {
        method = "manual";
        address1 = "${me.address}/32";
      }
      // extraIPv4;
    ipv6.method = "disabled";
  };
in {
  # ── Identity ───────────────────────────────────────────
  networking.hostName = "travel-router";
  networking.domain = "internal.yomitosh.media";
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";
  i18n.extraLocaleSettings.LC_ALL = "en_GB.UTF-8";
  console.keyMap = "uk";

  # ── Nix settings ───────────────────────────────────────
  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    auto-optimise-store = true;
  };

  # ── Radios ─────────────────────────────────────────────
  # Onboard CYW43455 (brcmfmac) is the AP; the AWUS036ACS (in-kernel
  # rtw88_8821au, mainline from 6.13) is the upstream client. It has
  # open AP-mode bugs (lwfinger/rtw88#450) but works as a client, and its
  # external antenna helps with weak hotel WiFi.
  boot.kernelModules = ["rtw88_8821au"];

  # Pi 4 USB shares a 1200 mA budget; the adapter peaks at ~500 mA.
  hardware.raspberry-pi.config.all = {
    dt-overlays.disable-bt.enable = true;
    base-dt-params = {
      "act_led_trigger" = {
        enable = true;
        value = "none";
      };
      "pwr_led_trigger" = {
        enable = true;
        value = "none";
      };
      "eth_led0" = {
        enable = true;
        value = 4;
      };
      "eth_led1" = {
        enable = true;
        value = 4;
      };
    };
  };

  # Kernel names (eth0, wlanN) for ethernet; WiFi is renamed by driver so
  # the AP and uplink don't swap between boots. .link files apply via udev.
  networking.usePredictableInterfaceNames = lib.mkForce false;
  systemd.network.links = {
    "10-wlan-ap" = {
      matchConfig.Driver = "brcmfmac";
      linkConfig.Name = "wlan-ap";
    };
    "10-wlan-up" = {
      matchConfig.Driver = "rtw88_8821au";
      linkConfig.Name = "wlan-up";
    };
  };

  # ── Uplinks + VPN: NetworkManager ──────────────────────
  networking.useDHCP = false;
  networking.dhcpcd.enable = false;
  # hostapd warns that a WiFi interface is both client and AP: false positive,
  # NM drives wpa_supplicant over D-Bus and leaves wlan-ap unmanaged.
  networking.networkmanager = {
    enable = true;
    unmanaged = ["interface-name:wlan-ap"];
    ensureProfiles = {
      environmentFiles = [config.sops.templates."nm-wireguard.env".path];
      profiles = {
        # Home only: the tunnel plus the subnets in the home firewall's
        # wg_allowed_dst. Portals and browsing go straight out the uplink.
        vpn-split = mkWireguard {
          id = "VPN: home only";
          interface = "wg-split";
          allowedIPs = "10.13.13.0/24;10.1.5.0/24;10.1.10.0/24;10.1.50.0/24;";
          autoconnect = true;
          # Above ethernet (100) and WiFi (600), so the network the Pi is
          # plugged into wins if a hotel, or home itself, uses these subnets.
          extraIPv4.route-metric = "700";
        };
        # Everything via the hub. Pass any captive portal on split first.
        # Negative dns-priority makes the hub the only resolver (no DNS leak).
        vpn-full = mkWireguard {
          id = "VPN: everything";
          interface = "wg-full";
          allowedIPs = "0.0.0.0/0;";
          autoconnect = false;
          extraIPv4 = {
            dns = "${wg.hub.address};";
            dns-priority = "-50";
          };
        };
      };
    };
    # One VPN at a time, plus the full-tunnel kill switch. Bringing up full
    # drops split and blocks AP traffic from leaving any way but wg-full. The
    # block stays if wg-full goes down; only bringing up split lifts it.
    # A reboot comes back on split.
    dispatcherScripts = [
      {
        source = pkgs.writeShellScript "vpn-exclusive" ''
          nmcli=${pkgs.networkmanager}/bin/nmcli
          iptables=${pkgs.iptables}/bin/iptables
          rule="FORWARD -i wlan-ap ! -o wg-full -j REJECT"
          case "$1:$2" in
            wg-full:up)
              $iptables -C $rule 2>/dev/null || $iptables -I $rule
              $nmcli connection down "VPN: home only" || true
              ;;
            wg-split:up)
              $iptables -D $rule 2>/dev/null || true
              $nmcli connection down "VPN: everything" || true
              ;;
          esac
        '';
      }
    ];
    settings = {
      # Per-uplink portal/online checks; uplinks without internet lose
      # their default route to ones that have it.
      connectivity = {
        uri = "http://nmcheck.gnome.org/check_network_status.txt";
        interval = 60;
      };
      connection = {
        # Keep retrying saved networks (hotel WiFi drops) instead of giving
        # up after 4 attempts.
        "connection.autoconnect-retries" = 0;
        # Random MAC per network, stable across reconnects so captive
        # portals don't ask again after a drop.
        "wifi.cloned-mac-address" = "stable";
        "ethernet.cloned-mac-address" = "stable";
      };
    };
  };

  # ── AP: hostapd + dnsmasq ──────────────────────────────
  # Uncommon subnet so it doesn't clash with hotel networks.
  networking.interfaces.wlan-ap.ipv4.addresses = [{inherit (ap) address prefixLength;}];

  services.hostapd = {
    enable = true;
    radios.wlan-ap = {
      # The radio does one band at a time: 2.4 GHz works with every device.
      band = "2g";
      channel = 1;
      countryCode = "GB";
      # 20 MHz: 40 would take most of the crowded band.
      wifi4.capabilities = ["SHORT-GI-20"];
      # WiFi 5 is 5 GHz only.
      wifi5.enable = false;
      networks.wlan-ap = {
        ssid = "Airport-Travel";
        authentication = {
          # brcmfmac AP does plain WPA2-PSK; SHA256/SAE need PMF it lacks.
          mode = "wpa2-sha1";
          wpaPasswordFile = config.sops.secrets."hostapd/passphrase".path;
        };
      };
    };
  };

  # Start again when wlan-ap comes back: a radio firmware crash removes the
  # interface, which stops hostapd.
  systemd.services.hostapd.wantedBy = ["sys-subsystem-net-devices-wlan\\x2dap.device"];

  # dnsmasq serves the AP (and lo); upstream DNS comes from NetworkManager via
  # resolvconf, so captive portals resolve through the hotel's DNS.
  services.resolved.enable = false;
  services.dnsmasq = {
    enable = true;
    settings = {
      interface = "wlan-ap";
      # wlan-ap can appear after dnsmasq starts.
      bind-dynamic = true;
      domain-needed = true;
      bogus-priv = true;
      dhcp-range = ap.dhcpRange;
      dhcp-option = [
        "3,${ap.address}" # default gateway
        "6,${ap.address}" # DNS server
      ];
      cache-size = 1000;
      # Friendly names for Cockpit: https://travel-router. The Pi's own
      # /etc/hosts maps both to 127.0.0.2, which would win over address.
      no-hosts = true;
      address = "/travel-router/${config.networking.fqdn}/${ap.address}";
      # address only answers A; keep the other lookups off the uplink's DNS.
      local = "/${config.networking.fqdn}/";
      # Home names go to the hub, which forwards them home; public DNS answers
      # them with a Cloudflare wildcard.
      server = map (domain: "/${domain}/${wg.hub.address}") [
        "internal.yomitosh.media"
        "local.yomitosh.media"
      ];
    };
  };

  # AP clients masquerade out whichever interface routes them: eth0,
  # wlan-up or a wg-* tunnel.
  networking.nat = {
    enable = true;
    internalInterfaces = ["wlan-ap"];
  };

  # SSH (key-only) everywhere: first boot needs it over eth0 before the
  # secrets that bring up the AP and tunnel decrypt. DNS/DHCP/Cockpit on the
  # AP only.
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [22];
    interfaces.wlan-ap = {
      allowedTCPPorts = [53 80 config.services.cockpit.port];
      allowedUDPPorts = [53 67];
    };
    # node_exporter
    interfaces.wg-split.allowedTCPPorts = [config.services.prometheus.exporters.node.port];
    interfaces.wg-full.allowedTCPPorts = [config.services.prometheus.exporters.node.port];
    # Clamp TCP MSS so HTTPS doesn't stall over the tunnel's smaller MTU.
    # Keep home DNS lookups off the uplink while both VPNs are down. Deliberately
    # not in extraStopCommands: a reload runs those first, which would briefly
    # remove the rule.
    extraCommands = ''
      iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
      iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
      iptables -C OUTPUT -d ${wg.hub.address} ! -o wg-+ -j REJECT 2>/dev/null || iptables -A OUTPUT -d ${wg.hub.address} ! -o wg-+ -j REJECT
    '';
    extraStopCommands = ''
      iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    '';
  };

  # travel-router.local for Apple devices.
  services.avahi = {
    enable = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  # ── Cockpit (phone UI) ─────────────────────────────────
  # Networking page: pick upstream WiFi, toggle the VPN profiles.
  services.cockpit = {
    enable = true;
    port = 443;
    allowed-origins = [
      "https://${ap.address}"
      "https://travel-router"
      "https://travel-router.local"
      "https://${config.networking.fqdn}"
    ];
  };
  # Cockpit redirects plain HTTP to HTTPS. mkAfter: the module's list starts
  # with a reset entry.
  systemd.sockets.cockpit.listenStreams = lib.mkAfter ["80"];

  # ── Metrics ────────────────────────────────────────────
  # Scraped by the home firewall's Prometheus, over the VPN only.
  services.prometheus.exporters.node.enable = true;

  # First boot creates yomi before the SOPS key exists; without this the
  # password stays locked on later deploys.
  users.mutableUsers = false;
  users.users.yomi = {
    isNormalUser = true;
    extraGroups = ["wheel" "networkmanager"];
    hashedPasswordFile = config.sops.secrets."users/yomi/hashedPassword".path;
    openssh.authorizedKeys.keys = import ../shared/authorized-keys.nix {inherit inputs;};
  };

  # ── SSH ────────────────────────────────────────────────
  services.openssh = {
    enable = true;
    openFirewall = false; # firewall rule above opens 22
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };
  users.users.root.openssh.authorizedKeys.keys =
    import ../shared/authorized-keys.nix {inherit inputs;};

  # ── SOPS ───────────────────────────────────────────────
  # The Pi decrypts with /root/.ssh/id_ed25519 (see README).
  sops = {
    age.sshKeyPaths = ["/root/.ssh/id_ed25519"];
    defaultSopsFile = ./secrets.enc.yaml;
    secrets = {
      # Restart hostapd so a new passphrase applies on deploy.
      "hostapd/passphrase".restartUnits = ["hostapd.service"];
      "users/yomi/hashedPassword".neededForUsers = true;
      "wireguard/privateKey" = {};
    };
    templates."nm-wireguard.env".content = ''
      WG_PRIVATE_KEY=${config.sops.placeholder."wireguard/privateKey"}
    '';
  };

  # Uncompressed .img so Raspberry Pi Imager / balenaEtcher flash it directly.
  sdImage.compressImage = false;

  # ── System state ───────────────────────────────────────
  system.stateVersion = "26.05";
}
