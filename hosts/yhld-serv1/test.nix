# VM test of the yhld-serv1 modules (x86_64-linux only):
#   nix build .#checks.x86_64-linux.yhld-serv1 -L
#
#   yhld-serv1   the installed system minus what needs the real box (disko, GPU,
#           firmware) and with a test set of guests
#   trial   the USB stick modules, with internal and USB disks attached
{
  inputs,
  outputs,
}: let
  pkgs = inputs.nixpkgs-stable.legacyPackages.x86_64-linux;

  guestMac = "02:00:00:00:05:32";
  target = "nvme-WD_Blue_SN5100_2TB_254578801216";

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

  # Disks of the trial node, attached the way the real ones are; the test
  # script creates the image files.
  trialDisks = {
    target = "nvme,serial=254578801216";
    zfs = "nvme,serial=zfs";
    btrfs = "nvme,serial=btrfs";
    lvm = "scsi-hd,bus=scsi.0,serial=lvm";
    usb = "usb-storage,bus=xhci.0,serial=usb";
  };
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
        ./storage.nix
        ./shares.nix
        ./instances.nix
        ./backups.nix
      ];

      virtualisation = {
        cores = 4;
        memorySize = 4096;
        emptyDiskImages = [
          8192 # vdb: pool `ssd`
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

    nodes.trial = {lib, ...}: {
      imports = [
        ./configuration.nix
        ./networking.nix
        ./storage-base.nix
        ./incus.nix
        ./instance-tools.nix
        ./trial.nix
      ];

      virtualisation = {
        memorySize = 2048;
        qemu.options =
          ["-device virtio-scsi-pci,id=scsi" "-device qemu-xhci,id=xhci"]
          ++ lib.mapAttrsToList (name: device: "-drive if=none,id=${name},format=raw,file=${name}.img -device ${device},drive=${name}") trialDisks;
      };

      # QEMU cannot set the NVMe model: pass one disk off as the SN5100.
      services.udev.extraRules = lib.mkBefore ''
        SUBSYSTEM=="block", ATTRS{serial}=="254578801216", ENV{ID_SERIAL}="${lib.removePrefix "nvme-" target}"
        SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ATTRS{serial}=="254578801216", SYMLINK+="disk/by-id/${target}"
      '';
    };

    testScript = ''
      DM = "ls /sys/class/block | grep '^dm-'"
      LVM_RW = "--config 'activation/read_only_volume_list=[]'"

      WRITE = "dd if=/dev/zero of={} bs=4k count=1 oflag=direct"


      # ── trial ─────────────────────────────────────────────────────────────
      for name in ${builtins.toJSON (builtins.attrNames trialDisks)}:
          with open(trial.state_dir / f"{name}.img", "wb") as image:
              image.truncate(1024**3)


      def disk(serial: str) -> str:
          path = trial.succeed(f"lsblk -dno PATH,SERIAL | awk '$2 ~ /{serial}$/ {{ print $1 }}'").strip()
          assert path, f"no disk with serial {serial}"
          return path


      def usb_disk() -> str:
          trial.wait_until_succeeds("lsblk -dno TRAN | grep -qx usb", timeout=120)
          return trial.succeed("lsblk -dno PATH,TRAN | awk '$2 == \"usb\" { print $1 }'").strip()


      def read_only(device: str) -> bool:
          return trial.succeed(f"blockdev --getro {device}").strip() == "1"


      def retrigger() -> None:
          trial.succeed("udevadm control --reload", "udevadm trigger --subsystem-match=block --action=change --settle")


      def refused(reason: str, args: str = "") -> str:
          output = trial.fail(f"yhld-serv1-trial-install {args} 2>&1")
          assert reason in output, output
          return output


      UNLOCK_ALL = "/run/udev/rules.d/00-test-unlock.rules"
      TARGET = "/dev/disk/by-id/${target}"

      start_all()
      trial.wait_for_unit("multi-user.target")
      trial.succeed("udevadm settle")
      internal = [disk("zfs"), disk("btrfs"), disk("lvm")]
      usb = usb_disk()

      with subtest("internal disks are read-only, the USB disk is not"):
          for device in internal + [TARGET]:
              assert read_only(device), device
              trial.fail(WRITE.format(device))
          trial.fail(f"mkfs.ext4 -F {internal[0]}")
          trial.fail(f"zpool create -f tank {internal[0]}")
          assert not read_only(usb)
          trial.succeed(WRITE.format(usb))
          print(trial.succeed("yhld-serv1-trial-check"))

      with subtest("the stick asks for a lease instead of taking the static address"):
          trial.succeed("grep -F 'DHCP=ipv4' /etc/systemd/network/20-vmbr0.network")
          trial.fail("grep -F 'Address=' /etc/systemd/network/20-vmbr0.network")

      with subtest("installer: a blank target passes the disk check (and stops: no UEFI here)"):
          assert "is blank" in refused("not booted through UEFI")

      with subtest("only the flag for the target lifts the lock, and only for the target"):
          trial.succeed("touch /run/yhld-serv1-trial-install", f"blockdev --setrw {TARGET} {internal[0]}")
          retrigger()
          assert not read_only(TARGET)
          assert read_only(internal[0])
          assert "unlocked by yhld-serv1-trial-install" in trial.succeed("yhld-serv1-trial-check")
          trial.succeed("rm /run/yhld-serv1-trial-install")
          retrigger()
          assert read_only(TARGET)

      with subtest("leave a pool, a btrfs and a Proxmox-like VG on the disks"):
          # The lock re-applies to every new partition, so switch it off.
          trial.succeed(
              "mkdir -p /run/udev/rules.d",
              f"echo 'SUBSYSTEM==\"block\", ENV{{SERV1_TRIAL_WRITABLE}}=\"1\"' > {UNLOCK_ALL}",
              "udevadm control --reload",
              f"blockdev --setrw {TARGET} {' '.join(internal)}",
          )
          print(trial.fail("yhld-serv1-trial-check"))
          trial.succeed(
              f"zpool create -f tank {internal[0]}",
              f"mkfs.btrfs -f {internal[1]}",
              f"vgcreate pve {internal[2]}",
              f"lvcreate {LVM_RW} --type thin-pool -L 256M -n data pve",
              f"lvcreate {LVM_RW} --thin -V 64M -n vm-100-disk-0 pve/data",
          )

      with subtest("installer: refuses a target with foreign data, accepts its own layout"):
          trial.succeed(f"mkfs.ext4 -F {TARGET}", "udevadm settle")
          refused("neither blank nor an earlier yhld-serv1 install")
          trial.succeed(
              f"wipefs -a {TARGET}",
              f"printf 'label: gpt\\nsize=64M, name=disk-main-esp\\nsize=64M, name=disk-main-root\\nname=disk-main-zfs\\n' | sfdisk {TARGET}",
              "udevadm settle",
          )
          refused("pass --reinstall to wipe it")
          assert "earlier yhld-serv1 install" in refused("not booted through UEFI", "--reinstall")
          trial.succeed(f"sfdisk --part-label {TARGET} 3 data", "udevadm settle")
          refused("neither blank nor an earlier yhld-serv1 install")

      trial.shutdown()
      trial.start()
      trial.wait_for_unit("multi-user.target")
      trial.succeed("udevadm settle")

      with subtest("after a reboot nothing on the internal disks is in use or writable"):
          usb = usb_disk()
          for device in trial.succeed("lsblk -nro PATH,TRAN,TYPE | awk '$1 ~ /nvme|sd/ { print $1 }'").split():
              if not device.startswith(usb):
                  assert read_only(device), device
          assert trial.succeed("zpool list -H -o name").strip() == ""
          trial.succeed("zpool import | grep -F 'pool: tank'")
          trial.fail("zpool import tank")
          mounted = trial.succeed("awk '$3 ~ /btrfs|zfs/' /proc/mounts")
          assert mounted == "", mounted
          trial.succeed("mkdir -p /mnt")
          trial.fail(f"mount -w {disk('btrfs')} /mnt")
          trial.succeed("lvs pve/vm-100-disk-0")
          trial.fail(DM)
          trial.fail(WRITE.format(disk("zfs")))
          print(trial.succeed("yhld-serv1-trial-check"))

      with subtest("incus starts on demand, on a dir pool on the stick"):
          trial.fail("systemctl is-active incus.service")
          trial.succeed("incus list")
          trial.wait_for_unit("incus-preseed.service")
          trial.succeed("incus storage show default | grep -F 'driver: dir'")

      trial.shutdown()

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
          # Without pool `ssd` Incus must not start on some other storage.
          yhld_serv1.fail("systemctl is-active incus.service")
          yhld_serv1.succeed(
              "zpool create -o ashift=12 -O mountpoint=none -O compression=lz4 ssd /dev/vdb",
              "zfs create -o mountpoint=none ssd/incus",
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
              "incus storage show default | grep -F 'source: ssd/incus'",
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
          zvol = "ssd/incus/virtual-machines/vm.block"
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
    '';
  }
