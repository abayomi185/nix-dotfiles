# The Incus guests, applied with `yhld-serv1-instances apply` (see
# instance-tools.nix). Every address on vmbr0 is a DHCP lease; the reserved
# ones are keyed on MAC (hosts/firewall/dhcp.nix).
{lib, ...}: let
  # NICs sort by device name, so eth0 stays the first NIC in a VM; containers
  # get the name itself.
  nic = name: bridge: mac: {
    ${name} = {
      type = "nic";
      nictype = "bridged";
      parent = bridge;
      hwaddr = mac;
      inherit name;
    };
  };

  rootDisk = size: {
    root = {
      type = "disk";
      path = "/";
      pool = "fast1";
      inherit size;
    };
  };

  # Higher priorities start first.
  autostart = priority: {
    "boot.autostart" = "true";
    "boot.autostart.priority" = toString priority;
  };

  # Weekly export to the HDD pool (backups.nix).
  exported."user.backup" = "true";

  vm = {
    vmid,
    cpu,
    memory,
    disk,
    priority,
    nics,
    devices ? {},
    backup ? true,
  }: {
    type = "virtual-machine";
    description = "Proxmox VM ${toString vmid}";
    profiles = ["default" "vm"];
    config =
      {
        "limits.cpu" = toString cpu;
        "limits.memory" = memory;
      }
      // autostart priority
      // lib.optionalAttrs backup exported;
    devices = rootDisk disk // lib.mergeAttrsList nics // devices;
  };

  knode = vmid: priority: infraMac: clusterMac:
    lib.recursiveUpdate (vm {
      inherit vmid priority;
      # Rebuildable from the flake.
      # TODO(D7): k3s etcd snapshots to NFS instead.
      backup = false;
      cpu = 8;
      memory = "16GiB";
      disk = "64GiB";
      nics = [
        (nic "eth0" "vmbr0" infraMac)
        (nic "eth1" "vmbr2" clusterMac)
      ];
    }) {
      # Seconds a host shutdown waits before cutting the power (default 30):
      # `gracefulNodeShutdown` in hosts/knode (90) plus time for k3s to stop.
      config."boot.host_shutdown_timeout" = "180";
    };
in {
  # Incus starts autostart guests as soon as its daemon is up, so the daemon
  # waits for what the guests use: the k8s nodes mount the NFS exports.
  # Ordering only: the exports of a missing HDD pool do not keep the guests
  # down.
  systemd.services.incus.after = [
    "nfs-server.service"
  ];

  yhld-serv1.instances = {
    # ── NixOS VMs ─────────────────────────────────────────────────────────
    # The k3s server starts before its agents.
    knode1 = knode 701 30 "BC:24:11:24:10:3B" "BC:24:11:09:AB:21";
    knode2 = knode 702 20 "BC:24:11:34:E2:12" "BC:24:11:0A:46:A0";
    knode3 = knode 703 20 "BC:24:11:3B:26:F1" "BC:24:11:2B:93:43";
    # GPU agent (hosts/knode/nvidia.nix); never on Proxmox. The NVIDIA driver
    # in the guest idles the card; unclaimed on vfio-pci its fans run.
    knode6 = lib.recursiveUpdate (knode null 10 "BC:24:11:76:BA:30" "BC:24:11:76:BA:31") {
      description = "k3s GPU agent";
      config."limits.memory" = "32GiB";
      devices = {
        root.size = "128GiB";
        gpu = {
          type = "gpu";
          gputype = "physical";
          pci = "0000:81:00.0";
        };
      };
    };

    sonamesh = vm {
      vmid = 301;
      cpu = 2;
      memory = "2GiB";
      disk = "16GiB";
      priority = 10;
      nics = [
        (nic "eth0" "vmbr0" "BC:24:11:C4:7E:4B")
        # AirPlay 2 container (hosts/sonamesh/airplay.nix).
        (nic "eth1" "vmbr0" "BC:24:11:C4:7E:4C")
      ];
      # AMD USB controller carrying the UMC1820 audio interface.
      devices.usb-controller = {
        type = "pci";
        address = "0000:02:00.3";
      };
    };

    video-recorder = vm {
      vmid = 302;
      cpu = 2;
      memory = "2GiB";
      disk = "16GiB";
      priority = 10;
      nics = [(nic "eth0" "vmbr0" "BC:24:11:49:C2:EE")];
    };

    # Coding agents (hosts/agent-host); never on Proxmox. Not exported: work is
    # pushed to GitHub, and the VM is rebuildable from the flake.
    agent-host =
      vm {
        vmid = null;
        cpu = 8;
        memory = "12GiB";
        disk = "128GiB";
        priority = 0;
        backup = false;
        # The NAS trusts its NFS clients by address: drop anything this VM sends
        # from another one, and all IPv6 (unused here, but it could pose as a
        # router). Must match its reservation in hosts/firewall/dhcp.nix.
        nics = [
          (lib.recursiveUpdate (nic "eth0" "vmbr0" "BC:24:11:A6:E7:01") {
            eth0 = {
              "ipv4.address" = "10.1.5.112";
              "security.ipv4_filtering" = "true";
              "ipv6.address" = "none";
              "security.ipv6_filtering" = "true";
            };
          })
        ];
      }
      // {description = "Coding agents";};

    # ── Containers ────────────────────────────────────────────────────────
    # Ubuntu 24.04 with myst from ppa:mysteriumnetwork/node. `apply` only
    # creates empty instances: launch images:ubuntu/24.04 by hand, then apply.
    mysterium-node = {
      type = "container";
      description = "Mysterium VPN node";
      config =
        {
          "limits.cpu.allowance" = "50%";
          "limits.memory" = "512MiB";
          "security.nesting" = "true";
        }
        // autostart 0
        // exported;
      devices = nic "eth0" "vmbr0" "82:FB:1D:97:39:C5";
    };
  };
}
