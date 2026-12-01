# Guests moved over from Proxmox, applied with `yhld-serv1-instances apply` (see
# instance-tools.nix). MACs are the Proxmox ones: every address on vmbr0 is a
# DHCP lease keyed on MAC (hosts/firewall/dhcp.nix).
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
      pool = "default";
      inherit size;
    };
  };

  # Higher priorities start first.
  autostart = priority: {
    "boot.autostart" = "true";
    "boot.autostart.priority" = toString priority;
  };

  # Weekly export to mocrucial (backups.nix).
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
    vm {
      inherit vmid priority;
      # Rebuildable from the flake; 3×64G exports would not fit on mocrucial.
      # TODO(D7): k3s etcd snapshots to NFS instead.
      backup = false;
      cpu = 8;
      memory = "16GiB";
      disk = "64GiB";
      nics = [
        (nic "eth0" "vmbr0" infraMac)
        (nic "eth1" "vmbr2" clusterMac)
      ];
    };
in {
  # Incus starts autostart guests as soon as its daemon is up
  # (NixOS only wires incus-startup.service without socket activation, where
  # it merely waits for the daemon), so the daemon
  # waits for what the guests use: machine-learning binds /mnt/mofp0 and the
  # k8s nodes mount the NFS exports. Ordering only: a missing data disk
  # delays the guests, it does not keep them down.
  systemd.services.incus.after = [
    "mnt-mofp0.mount"
    "mnt-mospeed.mount"
    "mnt-mopower.mount"
    "mnt-mocrucial.mount"
    "nfs-server.service"
  ];

  yhld-serv1.instances = {
    # ── NixOS VMs ─────────────────────────────────────────────────────────
    # Disks: yhld-serv1-import-disk pve/vm-<vmid>-disk-1 <name>
    # The k3s server starts before its agents.
    knode1 = knode 701 30 "BC:24:11:24:10:3B" "BC:24:11:09:AB:21";
    knode2 = knode 702 20 "BC:24:11:34:E2:12" "BC:24:11:0A:46:A0";
    knode3 = knode 703 20 "BC:24:11:3B:26:F1" "BC:24:11:2B:93:43";

    sonamesh = vm {
      vmid = 301;
      cpu = 1;
      memory = "2GiB";
      disk = "16GiB";
      priority = 10;
      nics = [(nic "eth0" "vmbr0" "BC:24:11:C4:7E:4B")];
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

    # ── Containers ────────────────────────────────────────────────────────
    # Ubuntu 24.04. Rootfs:
    #   yhld-serv1-import-disk /mnt/mospeed/images/250/vm-250-disk-0.raw machine-learning
    # eth1's static 10.0.7.250/24 is configured inside the guest.
    # Not exported: the 507G rootfs does not fit on mocrucial. No scheduled
    # snapshots either: a week of them on a rootfs this size and this busy
    # could fill the single-disk guest pool.
    machine-learning = {
      type = "container";
      description = "Proxmox CT 250";
      config =
        {
          "limits.cpu" = "10";
          "limits.memory" = "64GiB";
          "security.nesting" = "true";
          "snapshots.schedule" = "@never";
          # Owner of the shared data on the host; see `exports` below.
          "raw.idmap" = ''
            uid 1001 1001
            gid 100 100'';
        }
        // autostart 5;
      devices =
        nic "eth0" "vmbr0" "4A:23:40:4C:78:7B"
        // nic "eth1" "vmbr2" "42:EB:1A:B1:49:F2"
        // {
          # RTX 3090; the guest brings its own userspace (see gpu.nix).
          gpu = {
            type = "gpu";
            gputype = "physical";
            pci = "0000:81:00.0";
            mode = "0666";
          };
          exports = {
            type = "disk";
            source = "/mnt/mofp0/data/machine_learning";
            path = "/exports";
          };
        };
    };

    # Ubuntu 20.04. Rootfs: yhld-serv1-import-disk pve/vm-602-disk-0 mysterium-node
    mysterium-node = {
      type = "container";
      description = "Proxmox CT 602";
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

    # Not migrated: 202 network-share (now shares.nix), 150 PBS and
    # 191 gpu-powersave (retired).
    # TODO(D9): 290 testbench. TODO(D10): stopped legacy guests.
  };
}
