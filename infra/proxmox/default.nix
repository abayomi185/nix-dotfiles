# Proxmox guests on YHLD-SERV1 (pve) and YHLD-SERV2 (pve-firewall).
# Rendered to Terraform JSON by terranix; run with `nix run .#proxmox -- plan`.
#
# NOTE: the API token can't change root-only settings (bind mounts, raw
# hostpci/usb ids, kvm args, hookscripts, idmaps). Those are declared so drift
# shows in plan, but changing them still needs root@pam on the host.
{
  config,
  lib,
  ...
}: let
  ref = name: "\${${name}}";
  varName = node: "${lib.replaceStrings ["-"] ["_"] node}_api_token";

  hosts = {
    pve = "pve.internal.yomitosh.media";
    pve-firewall = "pve-firewall.internal.yomitosh.media";
  };

  # Power state and free-form notes are managed in the UI, not here.
  lifecycle = {
    prevent_destroy = true;
    ignore_changes = ["started" "description"];
  };

  # ── Helpers ──────────────────────────────────────────────
  ctNic = bridge: mac: extra:
    {
      inherit bridge;
      mac_address = mac;
      firewall = true;
    }
    // extra;

  # network_device is a list of objects, so every field must be set.
  nic = bridge: mac: extra:
    ctNic bridge mac ({
        disconnected = false;
        enabled = true;
        model = "virtio";
        mtu = 0;
        queues = 0;
        rate_limit = 0;
        trunks = "";
        vlan_id = 0;
      }
      // extra);

  disk = interface: datastore: size: extra:
    {
      inherit interface size;
      datastore_id = datastore;
    }
    // extra;

  # iothread + ssd, as on every VM created since the switch to virtio-scsi-single.
  fastDisk = interface: datastore: size: extra:
    disk interface datastore size ({
        iothread = true;
        ssd = true;
      }
      // extra);

  pci = id: extra:
    {
      device = "hostpci0";
      inherit id;
      rombar = true;
    }
    // extra;

  efi = datastore: type: keys: {
    datastore_id = datastore;
    inherit type;
    pre_enrolled_keys = keys;
  };

  vm = node: id: cfg:
    lib.recursiveUpdate {
      provider = "proxmox.${node}";
      node_name = node;
      vm_id = id;
      bios = "ovmf";
      on_boot = false;
      machine = "q35";
      scsi_hardware = "virtio-scsi-single";
      operating_system.type = "l26";
      agent = {
        enabled = true;
        # Fail fast on guests without a running agent (default waits 15m).
        timeout = "15s";
      };
      reboot_after_update = false;
      inherit lifecycle;
    }
    cfg;

  ct = node: id: cfg: let
    c =
      lib.recursiveUpdate {
        provider = "proxmox.${node}";
        node_name = node;
        vm_id = id;
        unprivileged = true;
        features.nesting = true;
        console = {
          enabled = true;
          tty_count = 2;
          type = "tty";
        };
        operating_system = {
          type = "ubuntu";
          template_file_id = "";
        };
        inherit lifecycle;
      }
      cfg;
    # Read back as [], so pin it to keep plans clean.
    noOpts = m: m // {mount_options = [];};
  in
    c
    // {
      disk = noOpts c.disk;
      mount_point = map noOpts (c.mount_point or []);
    };

  # Legacy (pre virtio-scsi-single) VMs.
  legacy = {
    scsi_hardware = "virtio-scsi-pci";
  };

  knode = id: macs:
    vm "pve" id {
      name = "knode${toString (id - 700)}";
      tags = ["nixos"];
      on_boot = true;
      boot_order = ["scsi0" "net0"];
      cpu = {
        cores = 8;
        type = "x86-64-v2-AES";
      };
      memory.dedicated = 16384;
      efi_disk = efi "local-lvm" "4m" false;
      disk = [(fastDisk "scsi0" "local-lvm" 64 {})];
      network_device = [
        (nic "vmbr0" (lib.elemAt macs 0) {})
        (nic "vmbr2" (lib.elemAt macs 1) {})
      ];
    };

  ipv4 = address: {ipv4 = {inherit address;};};
in {
  terraform = {
    required_providers.proxmox.source = "bpg/proxmox";

    # State is committed to git, encrypted with a passphrase from sops.
    encryption = {
      key_provider.pbkdf2.state.passphrase = ref "var.state_passphrase";
      method.aes_gcm.state.keys = "key_provider.pbkdf2.state";
      state = {
        method = "method.aes_gcm.state";
        enforced = true;
      };
      plan = {
        method = "method.aes_gcm.state";
        enforced = true;
      };
    };
  };

  variable =
    {
      state_passphrase = {
        type = "string";
        sensitive = true;
      };
    }
    // lib.mapAttrs' (node: _:
      lib.nameValuePair (varName node) {
        type = "string";
        sensitive = true;
      })
    hosts;

  # Standalone nodes (not clustered), so one provider alias each.
  provider.proxmox =
    lib.mapAttrsToList (node: host: {
      alias = node;
      endpoint = "https://${host}:8006/";
      api_token = ref "var.${varName node}";
      insecure = true;
    })
    hosts;

  resource.proxmox_virtual_environment_vm = {
    # ── pve (YHLD-SERV1) ─────────────────────────────────────
    windows = vm "pve" 101 (legacy
      // {
        name = "Windows";
        machine = "pc-q35-8.1";
        operating_system.type = "win11";
        boot_order = [];
        hook_script_file_id = "local:snippets/nvidia-gpu.sh";
        hotplug = "network,usb";
        kvm_arguments = lib.concatStringsSep " " [
          "-cpu host,hv_relaxed,hv_spinlocks=0x1fff,hv_vapic,hv_time,+vmx,hv-frequencies,hv-reenlightenment,hv-stimer,hv-synic,+invtsc,hv-vpindex,hv_ipi,hv_tlbflush,hv_crash,hv_relaxed,hv_reset,hv-runtime,hv-vendor-id=101,kvm=off,+kvm_pv_eoi,+kvm_pv_unhalt,host-cache-info=on,apic=on,hv-avic,topoext=on,hypervisor=on"
          ''-smbios type=0,vendor="American Megatrends International LLC.",version=13.01,date=10/13/2023,release=5.27''
        ];
        cpu = {
          cores = 6;
          type = "host";
          affinity = "4,6,8,10,12,14";
        };
        memory = {
          dedicated = 16384;
          floating = 0;
        };
        efi_disk = efi "local-lvm" "4m" true;
        tpm_state = {
          datastore_id = "local-lvm";
          version = "v2.0";
        };
        disk = [
          (disk "scsi0" "local-lvm" 150 {
            discard = "on";
            ssd = true;
          })
          (disk "scsi1" "mospeed" 500 {
            file_format = "qcow2";
            discard = "on";
            backup = false;
          })
        ];
        network_device = [
          (nic "vmbr0" "6A:71:C8:45:71:CD" {rate_limit = 7.25;})
          (nic "vmbr1" "8A:36:09:2E:13:2D" {})
          (nic "vmbr4" "A2:85:FD:AD:04:F5" {})
        ];
        usb = map (host: {inherit host;}) [
          "1-9"
          "2497:5757"
          "1-9"
          "1-14"
          "1-9"
          "346e:0002"
          "152d:0583"
          "1-1"
          "1-7"
        ];
        smbios = {
          uuid = "2403fa94-225e-4f0e-9f33-d39237863f46";
          manufacturer = "NZXT";
          product = "N7 Z690";
          version = "To Be Filled By O.E.M.";
          serial = "To Be Filled By O.E.M.";
          sku = "To Be Filled By O.E.M.";
          family = "To Be Filled By O.E.M.";
        };
        vga.type = "none";
      });

    # No guest agent installed on the HiveOS VMs.
    hiveos-nvi = removeAttrs (vm "pve" 102 (legacy
      // {
        name = "HiveOS-NVI";
        boot_order = ["sata1" "ide2" "net0"];
        cpu = {
          cores = 2;
          type = "qemu64";
        };
        memory.dedicated = 2048;
        efi_disk = efi "local-lvm" "2m" false;
        cdrom = {
          interface = "ide2";
          file_id = "none";
        };
        disk = [(disk "sata1" "local-lvm" 7 {ssd = true;})];
        network_device = [(nic "vmbr0" "2E:ED:8F:EB:36:01" {model = "e1000";})];
        hostpci = [
          (pci "0000:01:00" {
            pcie = true;
            xvga = true;
          })
        ];
        vga.type = "none";
      })) ["agent"];

    hiveos-cpu = removeAttrs (vm "pve" 103 (legacy
      // {
        name = "HiveOS-CPU";
        boot_order = ["sata0" "ide2" "net0"];
        cpu = {
          cores = 5;
          type = "host";
          flags = ["+pdpe1gb"];
        };
        memory.dedicated = 5120;
        efi_disk = efi "local-lvm" "2m" false;
        cdrom = {
          interface = "ide2";
          file_id = "none";
        };
        disk = [(disk "sata0" "local-lvm" 7 {ssd = true;})];
        network_device = [(nic "vmbr0" "BE:20:58:C1:31:34" {model = "e1000";})];
        vga.type = "qxl";
      })) ["agent"];

    kali = vm "pve" 106 (legacy
      // {
        name = "Kali";
        boot_order = ["virtio0" "ide2" "net0"];
        cpu = {
          cores = 2;
          type = "qemu64";
        };
        memory.dedicated = 4096;
        efi_disk = efi "local-lvm" "2m" false;
        cdrom = {
          interface = "ide2";
          file_id = "none";
        };
        disk = [(disk "virtio0" "local-lvm" 30 {})];
        network_device = [(nic "vmbr0" "AE:EB:57:A8:9C:73" {})];
      });

    zorin-desktop = vm "pve" 107 (legacy
      // {
        name = "zorin-desktop";
        kvm_arguments = "-vnc 0.0.0.0:107";
        boot_order = ["virtio0"];
        cpu = {
          cores = 4;
          type = "host";
          flags = ["+aes"];
        };
        memory = {
          dedicated = 4096;
          floating = 0;
        };
        efi_disk = efi "local-lvm" "4m" true;
        disk = [(disk "virtio0" "local-lvm" 32 {})];
        network_device = [
          (nic "vmbr0" "72:C4:52:E8:F8:85" {})
          (nic "vmbr4" "BC:24:11:57:39:FB" {})
        ];
      });

    ubuntu-desktop = vm "pve" 109 (legacy
      // {
        name = "Ubuntu-desktop";
        kvm_arguments = "-vnc 0.0.0.0:109";
        boot_order = [];
        cpu = {
          cores = 4;
          type = "host";
          flags = ["+aes"];
        };
        memory = {
          dedicated = 16384;
          floating = 0;
        };
        efi_disk = efi "local-lvm" "4m" true;
        disk = [(disk "scsi0" "local-lvm" 32 {ssd = true;})];
        network_device = [(nic "vmbr0" "E2:AA:EF:8A:FB:AF" {})];
      });

    ros-vm = vm "pve" 112 (legacy
      // {
        name = "ros-vm";
        boot_order = ["scsi0" "net0"];
        cpu = {
          cores = 12;
          type = "host";
        };
        memory = {
          dedicated = 32768;
          floating = 0;
        };
        efi_disk = efi "local-lvm" "4m" true;
        disk = [(disk "scsi0" "mofp0" 150 {ssd = true;})];
        network_device = [
          (nic "vmbr0" "56:62:2C:B9:5E:1E" {})
          (nic "vmbr4" "8A:CF:9B:DB:7A:62" {})
        ];
        hostpci = [
          (pci "0000:01:00" {
            pcie = true;
            xvga = true;
          })
        ];
        usb = map (host: {inherit host;}) ["1-5" "1-6"];
        vga.type = "none";
      });

    pbs = vm "pve" 150 {
      name = "PBS";
      on_boot = true;
      boot_order = ["scsi0" "ide2" "net0"];
      cpu = {
        cores = 2;
        type = "x86-64-v2-AES";
        limit = 2;
      };
      memory = {
        dedicated = 8192;
        floating = 0;
      };
      efi_disk = efi "mofp0" "4m" true;
      cdrom = {
        interface = "ide2";
        file_id = "local:iso/proxmox-backup-server_4.1-1.iso";
      };
      disk = [(fastDisk "scsi0" "mofp0" 500 {})];
      network_device = [(nic "vmbr0" "BC:24:11:11:36:12" {})];
    };

    gpu-powersave = vm "pve" 191 {
      name = "gpu-powersave";
      machine = "pc-q35-8.1";
      boot_order = ["scsi0"];
      cpu = {
        cores = 1;
        type = "host";
        limit = 1;
      };
      memory = {
        dedicated = 2048;
        floating = 0;
      };
      efi_disk = efi "local-lvm" "4m" true;
      disk = [(fastDisk "scsi0" "mofp0" 25 {discard = "on";})];
      network_device = [
        (nic "vmbr0" "BC:24:11:5A:49:8D" {disconnected = true;})
        (nic "vmbr2" "BC:24:11:B9:62:F4" {})
      ];
    };

    sonamesh = vm "pve" 301 {
      name = "sonamesh";
      on_boot = true;
      boot_order = ["scsi0" "net0"];
      cpu = {
        cores = 1;
        type = "x86-64-v2-AES";
      };
      memory.dedicated = 2048;
      efi_disk = efi "local-lvm" "4m" false;
      disk = [(fastDisk "scsi0" "local-lvm" 16 {})];
      network_device = [(nic "vmbr0" "BC:24:11:C4:7E:4B" {})];
      # USB controller of YHLD-AUIF1
      hostpci = [
        (pci "0000:02:00.3" {
          pcie = true;
          rombar = false;
        })
      ];
    };

    video-recorder = vm "pve" 302 {
      name = "video-recorder";
      on_boot = true;
      boot_order = ["scsi0"];
      cpu.cores = 2;
      memory.dedicated = 2048;
      efi_disk = efi "local-lvm" "4m" false;
      disk = [(fastDisk "scsi0" "local-lvm" 16 {})];
      network_device = [(nic "vmbr0" "BC:24:11:49:C2:EE" {})];
    };

    knode1 = knode 701 ["BC:24:11:24:10:3B" "BC:24:11:09:AB:21"];
    knode2 = knode 702 ["BC:24:11:34:E2:12" "BC:24:11:0A:46:A0"];
    knode3 = knode 703 ["BC:24:11:3B:26:F1" "BC:24:11:2B:93:43"];

    # ── pve-firewall (YHLD-SERV2) ────────────────────────────
    home-assistant = vm "pve-firewall" 305 {
      name = "home-assistant";
      on_boot = true;
      startup.order = 2;
      boot_order = ["scsi0"];
      cpu = {
        cores = 2;
        type = "x86-64-v3";
      };
      memory.dedicated = 2048;
      efi_disk = efi "local-lvm" "4m" false;
      disk = [(fastDisk "scsi0" "local-lvm" 24 {discard = "on";})];
      network_device = [
        (nic "vmbr5" "BC:24:11:FF:75:62" {
          firewall = false;
          vlan_id = 10;
        })
      ];
    };

    firewall = vm "pve-firewall" 506 {
      name = "firewall";
      tags = ["nixos"];
      on_boot = true;
      boot_order = ["scsi0"];
      cpu = {
        cores = 2;
        type = "x86-64-v3";
        limit = 2;
      };
      memory.dedicated = 2048;
      efi_disk = efi "local-lvm" "4m" false;
      cdrom = {
        interface = "ide2";
        file_id = "local:iso/nixos-minimal-26.05.1183.6b316287bae2-x86_64-linux.iso";
      };
      disk = [(fastDisk "scsi0" "local-lvm" 24 {discard = "on";})];
      # vmbr0 WAN, vmbr1 OOB, vmbr2-4 LAN ports, vmbr5 trunk to SWCH2
      network_device = lib.imap0 (i: mac: nic "vmbr${toString i}" mac {firewall = false;}) [
        "BC:24:11:51:30:B7"
        "BC:24:11:B4:EF:0D"
        "BC:24:11:CC:64:55"
        "BC:24:11:66:B5:B9"
        "BC:24:11:37:82:FC"
        "BC:24:11:96:2E:53"
      ];
    };

    knode4 = vm "pve-firewall" 704 {
      name = "knode4";
      tags = ["nixos"];
      on_boot = true;
      startup.up_delay = 300;
      boot_order = ["scsi0" "net0"];
      cpu = {
        cores = 2;
        type = "x86-64-v2-AES";
      };
      memory.dedicated = 2048;
      efi_disk = efi "local-lvm" "4m" false;
      disk = [(fastDisk "scsi0" "local-lvm" 32 {discard = "on";})];
      network_device = [(nic "vmbr5" "BC:24:11:8B:0C:40" {vlan_id = 5;})];
      # iGPU SR-IOV VF
      hostpci = [(pci "0000:00:02.1" {})];
    };
  };

  resource.proxmox_virtual_environment_container = {
    # ostype "unmanaged" (NixOS) has no operating_system block.
    network-share = removeAttrs (ct "pve" 202 {
      unprivileged = false;
      start_on_boot = true;
      startup.order = 4;
      tags = ["nixos"];
      console.type = "console";
      cpu.limit = 8;
      memory = {
        dedicated = 2048;
        swap = 0;
      };
      features.mount = ["nfs" "cifs"];
      disk = {
        datastore_id = "local-lvm";
        size = 12;
      };
      mount_point =
        map (path: {
          volume = path;
          inherit path;
        }) [
          "/mnt/mopower"
          "/mnt/mospeed"
          "/mnt/mofp0/kubernetes/home-cluster/configs"
          "/mnt/mofp0/kubernetes/home-cluster/data"
          "/mnt/mofp0/backups/TimeMachine"
          "/mnt/mofp0/data"
        ];
      initialization = {
        hostname = "network-share";
        ip_config = [(ipv4 "dhcp")];
      };
      network_interface = [
        (ctNic "vmbr0" "BA:63:03:3D:DB:ED" {name = "eth0";})
        (ctNic "vmbr1" "3E:7D:3A:7D:BB:43" {name = "eth1";})
        (ctNic "vmbr2" "4E:08:AB:17:5C:81" {name = "eth2";})
      ];
    }) ["operating_system"];

    ros-docker = ct "pve" 211 {
      start_on_boot = false;
      cpu.limit = 4;
      memory = {
        dedicated = 3072;
        swap = 2048;
      };
      disk = {
        datastore_id = "local-lvm";
        size = 8;
      };
      initialization = {
        hostname = "ros-docker";
        dns.servers = ["1.1.1.1"];
        ip_config = [(ipv4 "dhcp")];
      };
      network_interface = [(ctNic "vmbr0" "02:6D:8C:18:CD:BA" {name = "eth0";})];
    };

    # NOTE: NVIDIA device passthrough (lxc.cgroup2/lxc.mount.entry) is raw LXC
    # config the provider can't manage; it stays in /etc/pve/lxc/250.conf.
    machine-learning = ct "pve" 250 {
      start_on_boot = true;
      cpu.limit = 10;
      memory = {
        dedicated = 65536;
        swap = 16384;
      };
      disk = {
        datastore_id = "mospeed";
        size = 600;
      };
      mount_point = [
        {
          volume = "/mnt/mofp0/data/machine_learning";
          path = "/exports";
        }
      ];
      # Pass host uid 1001 / gid 100 through; shift the rest.
      idmap = [
        {
          type = "uid";
          container_id = 0;
          host_id = 100000;
          size = 1001;
        }
        {
          type = "gid";
          container_id = 0;
          host_id = 100000;
          size = 100;
        }
        {
          type = "uid";
          container_id = 1001;
          host_id = 1001;
          size = 1;
        }
        {
          type = "gid";
          container_id = 100;
          host_id = 100;
          size = 1;
        }
        {
          type = "uid";
          container_id = 1002;
          host_id = 101002;
          size = 64534;
        }
        {
          type = "gid";
          container_id = 101;
          host_id = 100101;
          size = 65435;
        }
      ];
      initialization = {
        hostname = "machine-learning";
        ip_config = [
          (ipv4 "dhcp")
          (ipv4 "10.0.7.250/24")
        ];
      };
      network_interface = [
        (ctNic "vmbr0" "4A:23:40:4C:78:7B" {name = "eth0";})
        (ctNic "vmbr2" "42:EB:1A:B1:49:F2" {name = "eth1";})
      ];
    };

    testbench = ct "pve" 290 {
      start_on_boot = true;
      cpu.limit = 12;
      memory = {
        dedicated = 4096;
        swap = 0;
      };
      disk = {
        datastore_id = "local-lvm";
        size = 35;
      };
      initialization = {
        hostname = "testbench";
        ip_config = [(ipv4 "dhcp")];
      };
      network_interface = [(ctNic "vmbr0" "BE:8B:2E:DC:82:B2" {name = "eth0";})];
    };

    render-farm = ct "pve" 601 {
      start_on_boot = false;
      startup.order = 12;
      cpu.limit = 6;
      memory = {
        dedicated = 11264;
        swap = 2048;
      };
      disk = {
        datastore_id = "local-lvm";
        size = 20;
      };
      initialization = {
        hostname = "render-farm";
        ip_config = [(ipv4 "dhcp")];
      };
      network_interface = [(ctNic "vmbr0" "4E:44:7A:5C:D0:2C" {name = "eth0";})];
    };

    mysterium-node = ct "pve" 602 {
      start_on_boot = true;
      startup.order = 11;
      cpu.limit = 0.5;
      disk = {
        datastore_id = "local-lvm";
        size = 8;
      };
      initialization = {
        hostname = "mysterium-node";
        ip_config = [(ipv4 "dhcp")];
      };
      network_interface = [(ctNic "vmbr0" "82:FB:1D:97:39:C5" {name = "eth0";})];
    };
  };

  # NOTE: one-off; adopt the existing guests. Drop once applied.
  import = lib.flatten (lib.mapAttrsToList (type: guests:
    lib.mapAttrsToList (name: r: {
      to = "${type}.${name}";
      id = "${r.node_name}/${toString r.vm_id}";
      inherit (r) provider;
    })
    guests) {
    proxmox_virtual_environment_vm = config.resource.proxmox_virtual_environment_vm;
    proxmox_virtual_environment_container = config.resource.proxmox_virtual_environment_container;
  });
}
