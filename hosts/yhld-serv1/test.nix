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

  # NixOS container image to import as a guest's rootfs.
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
          512 # vdc: mofp0
          512 # vdd: pool `yhlp-bulk1`
          512 # vde: pool `yhlp-fast1`
        ];
        # Same mounts as the host, except mofp0, which goes by UUID there.
        fileSystems =
          (import ./storage.nix).fileSystems
          // {
            "/mnt/mofp0" = {
              device = "/dev/vdc";
              fsType = "btrfs";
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
              "ipv4.address" = "10.1.5.50";
              "security.ipv4_filtering" = "true";
              "ipv6.address" = "none";
              "security.ipv6_filtering" = "true";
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

      with subtest("first boot: lay out what disko leaves behind"):
          # Without pool `yhlp-gues1` Incus must not start on some other storage.
          yhld_serv1.fail("systemctl is-active incus.service")
          yhld_serv1.succeed(
              "zpool create -o ashift=12 -O mountpoint=none -O compression=lz4 yhlp-gues1 /dev/vdb",
              "zfs create -o mountpoint=none yhlp-gues1/incus",
          )
          yhld_serv1.wait_for_unit("mnt-mofp0.mount")
          yhld_serv1.succeed(
              "zpool create -o ashift=12 -O mountpoint=none yhlp-fast1 /dev/vde",
              "zfs create -o mountpoint=legacy yhlp-fast1/kubernetes",
              "mkdir -p /mnt/mofp0/data/NAS-YOM /mnt/mopower/swarm-data /mnt/mofp0/kubernetes",
              "mount -t zfs yhlp-fast1/kubernetes /mnt/mofp0/kubernetes",
              "mkdir -p /mnt/mofp0/kubernetes/home-cluster/configs /mnt/mofp0/kubernetes/home-cluster/data",
          )
          yhld_serv1.shutdown()

      yhld_serv1.start()
      yhld_serv1.wait_for_unit("multi-user.target")

      with subtest("without the HDD pool: k8s exports only, no SMB or FTP"):
          check_host_network()
          yhld_serv1.wait_for_unit("nfs-server.service")
          yhld_serv1.succeed("showmount -e localhost | grep -F /mnt/mofp0/kubernetes/home-cluster/configs")
          yhld_serv1.succeed("mkdir -p /tmp/nfs", "mount -t nfs 10.0.7.202:/mnt/mofp0/kubernetes/home-cluster/configs /tmp/nfs", "umount /tmp/nfs")
          for export in ["/mnt/mofp0/data/NAS-YOM", "/mnt/mopower/swarm-data"]:
              for version in ["3", "4.2"]:
                  yhld_serv1.fail(f"timeout 60 mount -t nfs -o retry=0,vers={version} 10.0.7.202:{export} /tmp/nfs")
          for unit in ["samba-smbd", "vsftpd"]:
              yhld_serv1.fail(f"systemctl is-active {unit}.service")

      with subtest("the HDD pool turns up after boot"):
          yhld_serv1.succeed(
              "zpool create -o ashift=12 -O mountpoint=none yhlp-bulk1 /dev/vdd",
              "for name in data media backups games timemachine; do zfs create -o mountpoint=legacy yhlp-bulk1/$name; done",
              "zfs create -o mountpoint=none -o readonly=on yhlp-bulk1/replica",
              "mount -t zfs yhlp-bulk1/data /mnt/mofp0/data",
              "mkdir /mnt/mofp0/data/NAS-YOM",
              "umount /mnt/mofp0/data",
              "zpool export yhlp-bulk1",
              # README.md
              "systemctl start samba-smbd vsftpd /mnt/yhlp-bulk1/backups",
              "exportfs -f",
          )
          for export in ["/mnt/mofp0/data/NAS-YOM", "/mnt/mopower/swarm-data"]:
              yhld_serv1.succeed(f"mount -t nfs 10.0.7.202:{export} /tmp/nfs", "umount /tmp/nfs")

      with subtest("the HDD pool gets daily snapshots, except Time Machine"):
          yhld_serv1.succeed("systemctl start sanoid.service")
          for dataset in ["backups", "data", "games", "media"]:
              yhld_serv1.wait_until_succeeds(f"zfs list -H -t snapshot -o name yhlp-bulk1/{dataset} | grep _daily", timeout=60)
          yhld_serv1.fail("zfs list -H -t snapshot -o name yhlp-bulk1/timemachine | grep _daily")

      with subtest("k8s data is snapshotted and copied to the HDD pool"):
          yhld_serv1.wait_until_succeeds("zfs list -H -t snapshot -o name yhlp-fast1/kubernetes | grep _daily", timeout=60)
          yhld_serv1.succeed("mkdir /tmp/replica")
          # A full copy, then an incremental one.
          for name in ["first", "second"]:
              yhld_serv1.succeed(f"touch /mnt/mofp0/kubernetes/{name}", "systemctl start syncoid-yhlp-fast1-kubernetes.service")
              yhld_serv1.wait_until_succeeds("! systemctl is-active syncoid-yhlp-fast1-kubernetes.service", timeout=60)
              yhld_serv1.succeed(
                  "mount -t zfs -o ro,zfsutil yhlp-bulk1/replica/kubernetes /tmp/replica",
                  f"test -e /tmp/replica/{name}",
                  "umount /tmp/replica",
              )
          yhld_serv1.succeed("zfs list -H -t snapshot -o name yhlp-bulk1/replica/kubernetes | grep _daily")
          # syncoid removes its previous snapshot on both sides.
          for dataset in ["yhlp-fast1/kubernetes", "yhlp-bulk1/replica/kubernetes"]:
              count = yhld_serv1.succeed(f"zfs list -H -t snapshot -o name {dataset} | grep -c @syncoid_").strip()
              assert count == "1", f"{dataset}: {count} syncoid snapshots"

      with subtest("bridges hold every address before any guest exists"):
          check_host_network()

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
          yhld_serv1.succeed("findmnt -no SOURCE /mnt/mofp0/data | grep -Fx yhlp-bulk1/data")

      with subtest("a file deleted over SMB lands in the recycle bin"):
          bin = "/mnt/mofp0/data/.recycle/sambayom"
          yhld_serv1.succeed(
              "printf 'test\\ntest\\n' | smbpasswd -s -a sambayom",
              "chown sambayom:users /mnt/mofp0/data/NAS-YOM",
              # A bin sambayom can't write to is repaired when smbd starts.
              f"chown 1000:users {bin}/.. {bin} && chmod 700 {bin}/.. {bin}",
              "systemctl restart samba-smbd.service",
              "echo hello > /tmp/deleted",
          )
          smb = "smbclient //localhost/SharedData/ -U sambayom%test -D NAS-YOM -c"
          yhld_serv1.wait_until_succeeds(f"{smb} 'put /tmp/deleted deleted'")
          # The purge goes by when a file was deleted, not by its own age.
          yhld_serv1.succeed("touch -d '200 days ago' /mnt/mofp0/data/NAS-YOM/deleted", f"{smb} 'del deleted'")
          yhld_serv1.fail("test -e /mnt/mofp0/data/NAS-YOM/deleted")
          yhld_serv1.succeed("systemctl start samba-recycle-purge.service", f"grep hello {bin}/NAS-YOM/deleted")

      with subtest("disk image import into a stopped VM"):
          zvol = "yhlp-gues1/incus/virtual-machines/vm.block"
          yhld_serv1.succeed("dd if=/dev/urandom of=/root/vm.raw bs=1M count=48")
          checksum = yhld_serv1.succeed("sha256sum < /root/vm.raw").split()[0]
          yhld_serv1.succeed("yhld-serv1-instances apply vm", "yhld-serv1-instances diff vm", "yhld-serv1-import-disk /root/vm.raw vm")
          # The tool left the zvol hidden again.
          assert yhld_serv1.succeed(f"zfs get -H -o value volmode {zvol}").strip() == "none"
          yhld_serv1.succeed(f"zfs set volmode=dev {zvol}", "udevadm settle")
          copied = yhld_serv1.succeed(f"head -c {48 * 1024 * 1024} /dev/zvol/{zvol} | sha256sum").split()[0]
          yhld_serv1.succeed(f"zfs set volmode=none {zvol}")
          assert copied == checksum, f"zvol {copied} != image {checksum}"
          # The source is what it was.
          assert yhld_serv1.succeed("sha256sum < /root/vm.raw").split()[0] == checksum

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

      with subtest("a guest on the infra VLAN that is not an NFS client is refused"):
          guest("showmount -e 10.1.5.124")
          guest("! mount -t nfs 10.1.5.124:/mnt/mofp0/data/NAS-YOM /mnt")

      with subtest("a guest with an IP filter cannot use an NFS client's address"):
          guest("ip addr add 10.1.5.71/24 dev eth0")
          guest("ping -c 2 -W 2 -I 10.1.5.50 10.1.5.124")
          guest("! ping -c 2 -W 2 -I 10.1.5.71 10.1.5.124")
          link_local = yhld_serv1.succeed("ip -6 -o addr show dev vmbr0 scope link").split()[3].split("/")[0]
          guest(f"! ping -c 2 -W 2 {link_local}%eth0")

      with subtest("drift shows in diff and apply removes it"):
          yhld_serv1.fail("yhld-serv1-instances diff guest")
          yhld_serv1.succeed("incus stop guest", "yhld-serv1-instances apply guest", "yhld-serv1-instances diff guest")
          # A guest that has run under Incus is not overwritten by mistake.
          output = yhld_serv1.fail("yhld-serv1-import-disk ${guestImage}/nixos-lxc-image-x86_64-linux.squashfs guest 2>&1")
          assert "has run under Incus" in output, output

      yhld_serv1.shutdown()
      yhld_serv1.start()
      yhld_serv1.wait_for_unit("multi-user.target")

      with subtest("after a reboot: preseed, addresses, guest autostart"):
          yhld_serv1.wait_for_unit("incus-preseed.service")
          check_host_network()
          yhld_serv1.succeed("systemctl show -P After incus.service | grep -F mnt-mofp0.mount | grep -F nfs-server.service")
          wait_for_guest()

      with subtest("the hardware report runs and finds nothing unsafe"):
          print(yhld_serv1.succeed("yhld-serv1-check"))
    '';
  }
