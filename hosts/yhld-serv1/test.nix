# VM test of the yhld-serv1 modules (x86_64-linux only):
#   nix build .#checks.x86_64-linux.yhld-serv1 -L
#
# The installed system minus what needs the real box (disko, GPU, firmware),
# with a test set of guests.
{
  inputs,
  outputs,
}: let
  pkgs = inputs.nixpkgs-stable.legacyPackages.x86_64-linux;

  guestMac = "02:00:00:00:05:32";

  # NixOS container whose image stands in for a Proxmox container rootfs.
  guestImage =
    (inputs.nixpkgs-stable.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ({modulesPath, ...}: {
          imports = [(modulesPath + "/virtualisation/lxc-container.nix")];
          networking = {
            hostName = "guest";
            useDHCP = false;
            useNetworkd = true;
          };
          systemd.network.networks = {
            "10-eth0" = {
              matchConfig.Name = "eth0";
              address = ["10.1.5.50/24"];
            };
            "10-eth1" = {
              matchConfig.Name = "eth1";
              address = ["10.0.7.50/24"];
            };
          };
          services.resolved.enable = false;
          boot.supportedFilesystems = ["nfs"];
          documentation.enable = false;
          system.stateVersion = "26.05";
        })
      ];
    }).config.system.build.squashfs;
in
  pkgs.testers.runNixOSTest {
    name = "yhld-serv1";
    # The only x86_64 builder (ml) has no KVM and does not declare the `kvm`
    # feature; QEMU falls back to emulation, hence the long timeout.
    requiredFeatures.kvm = false;
    globalTimeout = 4 * 60 * 60;
    node.specialArgs = {inherit inputs outputs;};

    nodes.yhld-serv1 = {lib, ...}: {
      imports = [
        ./configuration.nix
        ./networking.nix
        ./storage-base.nix
        ./incus.nix
        ./instance-tools.nix
        ./guest-pool.nix
        ./check.nix
        ./storage.nix
        ./shares.nix
        ./instances.nix
        ./backups.nix
      ];

      virtualisation = {
        cores = 4;
        memorySize = 4096;
        emptyDiskImages = [
          8192 # vdb: pool `yhlp-gues1`
          1024 # vdc: VG `pve`
          512 # vdd: mofp0
          512 # vde: mospeed
          512 # vdf: mopower
          512 # vdg: mocrucial
        ];
        # Replaces the mounts by UUID of storage.nix.
        fileSystems = {
          "/mnt/mofp0" = {
            device = "/dev/vdd";
            fsType = "btrfs";
            autoFormat = true;
            options = ["nofail"];
          };
          "/mnt/mospeed" = {
            device = "/dev/vde";
            fsType = "ext4";
            autoFormat = true;
            options = ["nofail"];
          };
          "/mnt/mopower" = {
            device = "/dev/vdf";
            fsType = "ext4";
            autoFormat = true;
            options = ["nofail"];
          };
          "/mnt/mocrucial" = {
            device = "/dev/vdg";
            fsType = "ext4";
            autoFormat = true;
            options = ["nofail"];
          };
        };
      };

      # The second test NIC stands in for the X520 port.
      systemd.network.networks."10-uplink".matchConfig = lib.mkForce {Name = "eth1";};
      # virtio disks have no /dev/disk/by-id links.
      boot.zfs.devNodes = "/dev";
      boot.kernelModules = [
        "kvm-amd" # hardware-configuration.nix; Incus refuses VMs without /dev/kvm
        "nfsv4" # the guest mounts an export and cannot load modules
      ];

      yhld-serv1.instances = lib.mkForce {
        guest = {
          type = "container";
          config."boot.autostart" = "true";
          devices = {
            eth0 = {
              type = "nic";
              nictype = "bridged";
              parent = "vmbr0";
              hwaddr = guestMac;
              name = "eth0";
            };
            eth1 = {
              type = "nic";
              nictype = "bridged";
              parent = "vmbr2";
              name = "eth1";
            };
          };
        };
        vm = {
          type = "virtual-machine";
          profiles = ["default" "vm"];
          devices.root = {
            type = "disk";
            path = "/";
            pool = "default";
            size = "1GiB";
          };
        };
      };
    };

    testScript = ''
      DM = "ls /sys/class/block | grep '^dm-'"
      LVM_RW = "--config 'activation/read_only_volume_list=[]'"

      # ── yhld-serv1 ─────────────────────────────────────────────────────────────
      def check_host_network() -> None:
          for dev, addresses in {"vmbr0": ["10.1.5.12/24", "10.1.5.124/24"], "vmbr2": ["10.0.7.1/24", "10.0.7.202/24"]}.items():
              yhld_serv1.wait_until_succeeds(f"ip -4 -o addr show dev {dev} | grep -F 'inet {addresses[1]} '", timeout=120)
              # The host's own address comes first: it is the source address.
              yhld_serv1.succeed(f"ip -4 -o addr show dev {dev} | head -n 1 | grep -F 'inet {addresses[0]} '")
          for table in ["iptables", "ip6tables", "arptables"]:
              assert yhld_serv1.succeed(f"sysctl -n net.bridge.bridge-nf-call-{table}").strip() == "0"


      def guest(command: str) -> str:
          return yhld_serv1.succeed(f"incus exec guest --disable-stdin -- /run/current-system/sw/bin/bash -lc '{command}'")


      def wait_for_guest() -> None:
          yhld_serv1.wait_until_succeeds(
              "incus exec guest --disable-stdin -- /run/current-system/sw/bin/systemctl is-active multi-user.target",
              timeout=900,
          )


      yhld_serv1.wait_for_unit("multi-user.target")

      with subtest("first boot: lay out what disko and Proxmox leave behind"):
          # Without pool `yhlp-gues1` Incus must not start on some other storage.
          yhld_serv1.fail("systemctl is-active incus.service")
          yhld_serv1.succeed(
              "zpool create -o ashift=12 -O mountpoint=none -O compression=lz4 yhlp-gues1 /dev/vdb",
              "zfs create -o mountpoint=none yhlp-gues1/incus",
              "vgcreate pve /dev/vdc",
              f"lvcreate {LVM_RW} --type thin-pool -L 512M -n data pve",
              f"lvcreate {LVM_RW} --thin -V 64M -n vm-900-disk-0 pve/data",
              "dd if=/dev/urandom of=/dev/pve/vm-900-disk-0 bs=1M count=48 conv=fsync",
          )
          checksum = yhld_serv1.succeed("sha256sum < /dev/pve/vm-900-disk-0").split()[0]
          for mount in ["mofp0", "mospeed", "mopower", "mocrucial"]:
              yhld_serv1.wait_for_unit(f"mnt-{mount}.mount")
          yhld_serv1.succeed(
              "mkdir -p /mnt/mospeed/swarm-config /mnt/mopower/swarm-data /mnt/mofp0/data/NAS-YOM"
              " /mnt/mofp0/kubernetes/home-cluster/configs /mnt/mofp0/kubernetes/home-cluster/data"
          )
          yhld_serv1.shutdown()

      yhld_serv1.start()
      yhld_serv1.wait_for_unit("multi-user.target")

      with subtest("bridges hold every address before any guest exists"):
          check_host_network()

      with subtest("no LVM volume is active after boot"):
          yhld_serv1.fail(DM)

      with subtest("preseed applies on the zfs pool, and again after a daemon restart"):
          yhld_serv1.wait_for_unit("incus-preseed.service")
          yhld_serv1.succeed(
              "incus storage show default | grep -F 'driver: zfs'",
              "incus storage show default | grep -F 'source: yhlp-gues1/incus'",
              "incus profile show default | grep -F 'snapshots.expiry: 7d'",
              "incus profile show vm | grep -F 'security.secureboot'",
          )
          first = yhld_serv1.succeed("systemctl show -P InvocationID incus-preseed.service")
          yhld_serv1.succeed("systemctl restart incus.service")
          yhld_serv1.wait_for_unit("incus-preseed.service")
          assert first != yhld_serv1.succeed("systemctl show -P InvocationID incus-preseed.service")

      with subtest("shares are up"):
          for unit in ["nfs-server", "samba-smbd", "vsftpd", "avahi-daemon"]:
              yhld_serv1.wait_for_unit(f"{unit}.service")

      with subtest("a Proxmox guest disk does not activate by accident"):
          yhld_serv1.fail("lvchange -ay -K pve/vm-900-disk-0")
          yhld_serv1.fail(DM)

      with subtest("Proxmox disk import into a stopped VM"):
          zvol = "yhlp-gues1/incus/virtual-machines/vm.block"
          yhld_serv1.succeed("yhld-serv1-instances apply vm", "yhld-serv1-instances diff vm", "yhld-serv1-import-disk pve/vm-900-disk-0 vm")
          # The tool left the volume inactive and the zvol hidden again.
          yhld_serv1.fail(DM)
          assert yhld_serv1.succeed(f"zfs get -H -o value volmode {zvol}").strip() == "none"
          yhld_serv1.succeed(f"zfs set volmode=dev {zvol}", "udevadm settle")
          copied = yhld_serv1.succeed(f"head -c {64 * 1024 * 1024} /dev/zvol/{zvol} | sha256sum").split()[0]
          yhld_serv1.succeed(f"zfs set volmode=none {zvol}")
          assert copied == checksum, f"zvol {copied} != volume {checksum}"
          # The source is what it was.
          yhld_serv1.succeed(f"lvchange -ay -K {LVM_RW} pve/vm-900-disk-0", "udevadm settle")
          assert yhld_serv1.succeed("sha256sum < /dev/pve/vm-900-disk-0").split()[0] == checksum
          yhld_serv1.succeed("lvchange -an pve/vm-900-disk-0")
          yhld_serv1.fail(DM)

      with subtest("declared container: created, rootfs imported, started"):
          yhld_serv1.fail("yhld-serv1-instances diff guest")
          yhld_serv1.succeed(
              "yhld-serv1-instances apply guest",
              "yhld-serv1-instances diff guest",
              "yhld-serv1-import-disk ${guestImage}/nixos-lxc-image-x86_64-linux.squashfs guest",
              "incus start guest",
          )
          wait_for_guest()
          assert guest("cat /sys/class/net/eth0/address").strip() == "${guestMac}"
          yhld_serv1.succeed("bridge link show master vmbr0 | grep -F veth", "bridge link show master vmbr2 | grep -F veth")
          guest("ping -c 3 10.0.7.1 && ping -c 3 10.1.5.12")

      with subtest("applying again changes nothing and keeps Incus's own keys"):
          before = yhld_serv1.succeed("incus config show guest")
          assert "volatile.eth1.hwaddr" in before
          yhld_serv1.succeed("yhld-serv1-instances apply guest", "yhld-serv1-instances diff guest")
          assert before == yhld_serv1.succeed("incus config show guest")

      with subtest("guest mounts an export over the cluster bridge"):
          # NFS mounts need a privileged container; this is also drift.
          yhld_serv1.succeed("incus stop guest", "incus config set guest security.privileged=true", "incus start guest")
          wait_for_guest()
          guest("showmount -e 10.0.7.202 | grep -F NAS-YOM")
          guest("mkdir -p /mnt && mount -t nfs 10.0.7.202:/mnt/mofp0/data/NAS-YOM /mnt && echo hello > /mnt/from-guest && umount /mnt")
          assert yhld_serv1.succeed("cat /mnt/mofp0/data/NAS-YOM/from-guest").strip() == "hello"

      with subtest("drift shows in diff and apply removes it"):
          yhld_serv1.fail("yhld-serv1-instances diff guest")
          yhld_serv1.succeed("incus stop guest", "yhld-serv1-instances apply guest", "yhld-serv1-instances diff guest")
          # A guest that has run under Incus is not overwritten by mistake.
          output = yhld_serv1.fail("yhld-serv1-import-disk ${guestImage}/nixos-lxc-image-x86_64-linux.squashfs guest 2>&1")
          assert "has run under Incus" in output, output

      yhld_serv1.shutdown()
      yhld_serv1.start()
      yhld_serv1.wait_for_unit("multi-user.target")

      with subtest("after a reboot: preseed, addresses, guest autostart, nothing of Proxmox active"):
          yhld_serv1.wait_for_unit("incus-preseed.service")
          check_host_network()
          yhld_serv1.succeed("systemctl show -P After incus.service | grep -F mnt-mofp0.mount | grep -F nfs-server.service")
          wait_for_guest()
          yhld_serv1.fail(DM)

      with subtest("the hardware report runs and finds nothing unsafe"):
          print(yhld_serv1.succeed("yhld-serv1-check"))
    '';
  }
