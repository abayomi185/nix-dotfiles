# Networking — systemd-networkd. Bridge names match Proxmox so guest NICs map
# one to one.
#
#   bridge   address        ports                  role
#   ──────   ────────────   ────────────────────   ─────────────────────────
#   vmbr0    10.1.5.12/24   X520 port 2 (by MAC)   infra VLAN, all guests
#   vmbr2    10.0.7.1/24    none                   cluster network (k8s, NFS)
#
# Guests are bridged at layer 2 and never routed by the host. Only
# agent-host is filtered (instances.nix).
{
  networking = {
    hostName = "yhld-serv1";
    domain = "internal.yomitosh.media";
    useDHCP = false;
    useNetworkd = true;
    nameservers = ["10.1.5.1"];
    search = ["internal.yomitosh.media"];
    # Incus requires the nftables backend.
    nftables.enable = true;
  };
  # A static resolv.conf, as on Proxmox; also keeps mDNS to avahi alone.
  services.resolved.enable = false;

  systemd.network = {
    enable = true;

    netdevs = {
      "10-vmbr0".netdevConfig = {
        Name = "vmbr0";
        Kind = "bridge";
        # Pinned to the uplink's MAC, or the bridge takes the lowest MAC among
        # its ports and changes as guests start and stop.
        MACAddress = "2c:55:d3:cf:ef:ac";
      };
      "10-vmbr2".netdevConfig = {
        Name = "vmbr2";
        Kind = "bridge";
      };
    };

    networks = {
      # X520 port 2 (10G SFP+), the only cabled NIC.
      "10-uplink" = {
        matchConfig.PermanentMACAddress = "2c:55:d3:cf:ef:ac";
        networkConfig.Bridge = "vmbr0";
        linkConfig.RequiredForOnline = "enslaved";
      };
      "20-vmbr0" = {
        matchConfig.Name = "vmbr0";
        address = ["10.1.5.12/24"];
        gateway = ["10.1.5.1"];
        networkConfig.IPv6AcceptRA = false;
        linkConfig.RequiredForOnline = "routable";
      };
      "20-vmbr2" = {
        matchConfig.Name = "vmbr2";
        address = ["10.0.7.1/24"];
        networkConfig = {
          IPv6AcceptRA = false;
          # No ports until a guest starts; the host still serves NFS here.
          ConfigureWithoutCarrier = true;
        };
        linkConfig.RequiredForOnline = "no";
      };
    };
  };

  # Incus loads br_netfilter, which would push bridged guest traffic through
  # the host firewall. Keep the bridges plain layer 2, as on Proxmox.
  boot.kernel.sysctl = {
    "net.bridge.bridge-nf-call-iptables" = 0;
    "net.bridge.bridge-nf-call-ip6tables" = 0;
    "net.bridge.bridge-nf-call-arptables" = 0;
  };

  # The firewall only covers the host itself. SSH is open on every interface
  # (services.openssh); everything else is opened per bridge by its module.
}
