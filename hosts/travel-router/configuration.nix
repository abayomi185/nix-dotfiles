# Pi 4 travel router — system config.
#
# Topology:
#   hotel WiFi → wlan-up (USB) ┐                    ┌ wlan-ap (onboard, 5 GHz) ┐
#   hotel ethernet → eth0 ─────┴→ Pi (NAT) → br-ap ─┴ wlan-ap2g (USB, 2.4 GHz) ┴→ devices
#                                  └→ wg-split / wg-full → YHLD-VPSR1 hub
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

  ssid = "Airport-Travel";

  # Where dnsmasq sends lookups from the AP; ap-dns below switches it.
  apDns = "/run/dnsmasq-upstream.conf";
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
  # A radio does one band at a time, so there are three: the onboard CYW43455
  # (brcmfmac) is the 5 GHz AP, one USB adapter the 2.4 GHz AP and another the
  # uplink. See ./README.md for which goes where.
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

  # Kernel names (eth0, wlanN) for ethernet; WiFi is renamed so the radios
  # don't swap between boots. .link files apply via udev, the first that matches.
  networking.usePredictableInterfaceNames = lib.mkForce false;
  systemd.network.links = {
    "10-wlan-ap" = {
      matchConfig.Driver = "brcmfmac";
      linkConfig.Name = "wlan-ap";
    };
    # By port, as the USB adapters are identical.
    "10-wlan-ap2g" = {
      matchConfig = {
        Type = "wlan";
        Path = "platform-fd500000.pcie-pci-0000:01:00.0-usb-0:1.1:*";
      };
      linkConfig.Name = "wlan-ap2g";
    };
    # Any adapter in any other port.
    "20-wlan-up" = {
      matchConfig = {
        Type = "wlan";
        OriginalName = "wlan*"; # not mon-up below
      };
      linkConfig.Name = "wlan-up";
    };
  };

  # rtw88 powers an adapter down when it is idle, and the T3U Nano sooner or
  # later drops off USB as it wakes, until a reboot. An adapter with a monitor
  # interface up is never idle.
  systemd.services.wlan-up-awake = let
    device = "sys-subsystem-net-devices-wlan\\x2dup.device";
  in {
    description = "Keep the uplink adapter awake";
    after = [device];
    bindsTo = [device];
    wantedBy = [device];
    path = [pkgs.iw pkgs.iproute2];
    script = ''
      [ -e /sys/class/net/mon-up ] || iw dev wlan-up interface add mon-up type monitor flags none
      ip link set mon-up up
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
  };

  # ── Uplinks + VPN: NetworkManager ──────────────────────
  networking.useDHCP = false;
  networking.dhcpcd.enable = false;
  # hostapd warns that a WiFi interface is both client and AP: false positive,
  # NM drives wpa_supplicant over D-Bus and leaves the APs unmanaged.
  networking.networkmanager = {
    enable = true;
    unmanaged = ["interface-name:wlan-ap*" "interface-name:br-ap" "interface-name:mon-up"];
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
    # drops split and blocks AP traffic, and the DNS lookups dnsmasq makes for
    # it, from leaving any way but wg-full. The block stays if wg-full goes
    # down; only bringing up split lifts it. A reboot comes back on split.
    dispatcherScripts = let
      source = pkgs.writeShellScript "vpn-exclusive" ''
        PATH=${lib.makeBinPath [pkgs.networkmanager pkgs.iptables config.systemd.package]}
        kill_switch() {
          for cmd in iptables ip6tables; do
            for match in "FORWARD -i br-ap" "OUTPUT -m owner --uid-owner dnsmasq -p "{udp,tcp}" --dport 53"; do
              rule="$match ! -o wg-full -j REJECT"
              if [ "$1" = on ]; then
                $cmd -w -C $rule 2>/dev/null || $cmd -w -I $rule
              else
                $cmd -w -D $rule 2>/dev/null || true
              fi
            done
          done
        }
        case "$1:$2" in
          wg-full:pre-up)
            kill_switch on
            ;;
          wg-full:up)
            systemctl restart ap-dns # notice at once
            nmcli connection down "VPN: home only" || true
            ;;
          wg-split:up)
            kill_switch off
            nmcli connection down "VPN: everything" || true
            ;;
        esac
      '';
    in [
      {inherit source;}
      # Runs before the tunnel is up, so nothing slips past the kill switch.
      {
        inherit source;
        type = "pre-up";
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
  # hostapd adds each radio to the bridge, so devices can move between bands.
  networking.bridges.br-ap.interfaces = [];
  networking.interfaces.br-ap = {
    ipv4.addresses = [{inherit (ap) address prefixLength;}];
    # Made up. A bridge otherwise takes a radio's, so the gateway's would change
    # as radios come and go.
    macAddress = "02:00:00:00:fa:01";
  };

  services.hostapd = {
    enable = true;
    radios.wlan-ap = {
      band = "5g";
      # Non-DFS; brcmfmac AP fails on DFS channels.
      channel = 36;
      countryCode = "GB";
      # Channel 36 pairs with 40 above it.
      wifi4.capabilities = ["HT40+" "SHORT-GI-20" "SHORT-GI-40"];
      networks.wlan-ap = {
        inherit ssid;
        settings.bridge = "br-ap";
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
  systemd.services.hostapd = {
    # Otherwise hostapd makes the bridge, and this unit replaces it.
    requires = ["br-ap-netdev.service"];
    after = ["br-ap-netdev.service"];
    wantedBy = ["sys-subsystem-net-devices-wlan\\x2dap.device"];
  };

  # Its own service: the module runs every radio in one, which would take 5 GHz
  # down when the USB adapter is missing.
  systemd.services.hostapd-2g = let
    device = "sys-subsystem-net-devices-wlan\\x2dap2g.device";
  in {
    description = "2.4 GHz access point";
    requires = ["br-ap-netdev.service"];
    after = [device "br-ap-netdev.service"];
    bindsTo = [device];
    wantedBy = [device];
    # Not the template's restartUnits: that also starts a stopped unit, so a
    # deploy without the adapter would wait for it and fail.
    restartTriggers = [
      config.sops.templates."hostapd-2g.conf".file
      config.sops.secrets."hostapd/passphrase".sopsFileHash
    ];
    serviceConfig = {
      ExecStart = "${config.services.hostapd.package}/bin/hostapd ${config.sops.templates."hostapd-2g.conf".path}";
      Restart = "always";
      RestartSec = 5;
    };
  };
  # 20 MHz: 40 would take most of the crowded band.
  sops.templates."hostapd-2g.conf".content = ''
    interface=wlan-ap2g
    bridge=br-ap
    driver=nl80211
    ssid=${ssid}
    country_code=GB
    ieee80211d=1
    hw_mode=g
    channel=1
    ieee80211n=1
    ht_capab=[SHORT-GI-20]
    wmm_enabled=1
    auth_algs=1
    wpa=2
    wpa_key_mgmt=WPA-PSK
    rsn_pairwise=CCMP
    wpa_passphrase=${config.sops.placeholder."hostapd/passphrase"}
  '';

  # dnsmasq serves the AP. Lookups go through the VPN, so the hotel doesn't see
  # them. While the hub can't be reached, as before a captive portal's login,
  # they go to the hotel's DNS, unless full's kill switch is on.
  services.resolved.enable = false;
  systemd.services.ap-dns = {
    description = "Send the AP's DNS lookups through the VPN while it works";
    wantedBy = ["multi-user.target"];
    path = [pkgs.iproute2 pkgs.iptables pkgs.bind.host pkgs.wireguard-tools pkgs.diffutils];
    script = ''
      hub="nameserver ${wg.hub.address}"
      fails=0
      while true; do
        if iptables -w -C FORWARD -i br-ap ! -o wg-full -j REJECT 2>/dev/null ||
          timeout 3 host -W 2 nmcheck.gnome.org ${wg.hub.address} >/dev/null 2>&1; then
          fails=0
          if [ "$(cat ${apDns})" != "$hub" ]; then
            echo "$hub" > ${apDns}
            # clear-on-reload leaves connections still using the hotel's DNS.
            systemctl restart dnsmasq
          fi
        elif [ -n "$(ip route show default)" ]; then
          # A portal's DNS may have given a wrong address for the hub.
          timeout 5 wg set wg-split peer ${wg.hub.publicKey} endpoint ${wg.hub.endpoint} 2>/dev/null || true
          fails=$((fails + 1))
          if [ $fails -ge 3 ]; then
            cmp -s /etc/resolv.conf ${apDns} || cat /etc/resolv.conf > ${apDns}
          fi
        fi
        sleep 5
      done
    '';
    serviceConfig = {
      Restart = "always";
      RestartSec = 5;
    };
  };
  systemd.tmpfiles.rules = ["f ${apDns} 0644 root root - nameserver ${wg.hub.address}"];
  services.dnsmasq = {
    enable = true;
    # Only for the AP: the router needs its own lookups to find the hub while
    # the kill switch blocks dnsmasq's.
    resolveLocalQueries = false;
    settings = {
      interface = "br-ap";
      # br-ap can appear after dnsmasq starts.
      bind-dynamic = true;
      domain-needed = true;
      bogus-priv = true;
      dhcp-range = ap.dhcpRange;
      dhcp-option = [
        "3,${ap.address}" # default gateway
        "6,${ap.address}" # DNS server
      ];
      cache-size = 1000;
      resolv-file = apDns;
      # Drop the hub's answers on the way to the hotel's DNS: portals give their
      # own.
      clear-on-reload = true;
      # Friendly names for Cockpit: https://travel-router. The Pi's own
      # /etc/hosts maps both to 127.0.0.2, which would win over address.
      no-hosts = true;
      address = "/travel-router/${config.networking.fqdn}/${ap.address}";
      # address only answers A; keep the other lookups off the uplink's DNS.
      local = "/${config.networking.fqdn}/";
      # Home names only ever go to the hub, which forwards them home; public DNS
      # answers them with a Cloudflare wildcard.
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
    internalInterfaces = ["br-ap"];
  };

  # SSH (key-only) everywhere: first boot needs it over eth0 before the
  # secrets that bring up the AP and tunnel decrypt. DNS/DHCP/Cockpit on the
  # AP only.
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [22];
    interfaces.br-ap = {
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
