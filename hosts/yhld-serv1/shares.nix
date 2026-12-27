# NAS on the host: NFS, SMB/Time Machine and FTP. It answers as
# `network-share` (10.1.5.124, 10.0.7.202), the name k8s PVs, NFS mounts and
# Time Machine clients use.
{
  config,
  lib,
  utils,
  ...
}: let
  # NFS clients, with root access: name hosts on the infra VLAN, never the
  # subnet. Pods can land on any k3s node.
  k3sClients = [
    "10.0.7.0/24" # cluster network, k3s nodes only
    "10.1.5.71" # knode1
    "10.1.5.72" # knode2
    "10.1.5.73" # knode3
    "10.1.5.74" # knode4
    "10.1.5.76" # knode6
    "10.13.13.1" # yhld-vpsr1, over WireGuard
  ];
  videoRecorderIp = "10.1.5.105";

  # Name clients know the shares by (mDNS, NetBIOS, WSD).
  shareName = "network-share";

  timeMachineDir = "/mnt/yhlp-bulk1/timemachine";
  sharedDataDir = "/mnt/mofp0/data";
  nasYomDir = "/mnt/mofp0/data/NAS-YOM";
  nasYomFtpDir = "/mnt/mofp0/data/NAS-YOM/FTP";
  kubernetesDir = "/mnt/mofp0/kubernetes";
  kubernetesConfigsDir = "${kubernetesDir}/home-cluster/configs";
  kubernetesDataDir = "${kubernetesDir}/home-cluster/data";
  gamesDir = "/mnt/yhlp-bulk1/games";
  swarmDataDir = "/mnt/mopower/swarm-data";
  jellyfinDir = "/mnt/mopower/swarm-data/jellyfin";

  nfsExportOptions = "rw,sync,no_subtree_check,no_root_squash";
  mkNfsExport = path: clients: extraOptions:
    "${path} "
    + lib.concatMapStringsSep " " (client: "${client}(${nfsExportOptions}${extraOptions})") clients;

  recycle = {
    "recycle:repository" = ".recycle/%U";
    "recycle:keeptree" = "yes";
    "recycle:versions" = "yes";
    "recycle:touch" = "yes";
    "recycle:touch_mtime" = "no";
    "recycle:directory_mode" = "0777";
    "recycle:subdir_mode" = "0700";
    "recycle:exclude" = "";
    "recycle:exclude_dir" = "";
    "recycle:maxsize" = "0";
    "vfs objects" = "recycle catia fruit streams_xattr";
  };
  # The bin of every share that uses `recycle`.
  recycleBins = lib.mapAttrsToList (_: share: "${share.path}/.recycle/sambayom") (
    lib.filterAttrs (_: share: share ? "recycle:repository") config.services.samba.settings
  );

  # Never serve the empty mountpoints on the boot disk if a data disk is missing.
  needsBulkPool.unitConfig.RequiresMountsFor = [sharedDataDir swarmDataDir gamesDir timeMachineDir];

  # NFS: rpcbind, nfsd, statd, lockd, mountd. The cluster network (vmbr2)
  # only needs these.
  nfsPorts = [111 2049 4000 4001 4002];
  sharePorts = {
    allowedTCPPorts =
      nfsPorts
      ++ [
        # SMB, WSD
        139
        445
        5357
        # FTP: control, data
        2020
        2121
      ];
    allowedUDPPorts =
      nfsPorts
      ++ [
        # NetBIOS, WSD, mDNS
        137
        138
        3702
        5353
      ];
    # FTP passive
    allowedTCPPortRanges = [
      {
        from = 10000;
        to = 10100;
      }
    ];
  };
in {
  # ── Addresses ───────────────────────────────────────────────────────────
  # The NAS addresses, as secondaries after the host's own.
  systemd.network.networks = {
    "20-vmbr0".address = lib.mkAfter ["10.1.5.124/24"];
    "20-vmbr2".address = lib.mkAfter ["10.0.7.202/24"];
  };

  networking.firewall.interfaces = {
    vmbr0 = sharePorts;
    vmbr2 = {
      allowedTCPPorts = nfsPorts;
      allowedUDPPorts = nfsPorts;
    };
  };

  systemd.services = {
    # Most k8s apps only need the exports on the NVMe pool, so NFS starts
    # without the JBOD. Exports are only served while their pool is mounted
    # (`mountpoint`).
    # A JBOD lost at runtime is different: I/O on the pool hangs, and can tie up
    # every nfsd thread, until it is back.
    nfs-server = {
      unitConfig.RequiresMountsFor = kubernetesDir;
      after = map (dir: "${utils.escapeSystemdPath dir}.mount") [sharedDataDir swarmDataDir];
    };
    samba-smbd =
      needsBulkPool
      // {
        # Samba deletes for good, without a warning, when the user can't write
        # to their recycle bin.
        preStart =
          lib.concatMapStrings (bin: ''
            install -d -m 0755 -o root -g root ${lib.escapeShellArg (dirOf bin)}
            install -d -m 0700 -o sambayom -g users ${lib.escapeShellArg bin}
          '')
          recycleBins;
      };
    # Moving a file into the bin sets its ctime, so that is when it was deleted.
    samba-recycle-purge =
      needsBulkPool
      // {
        description = "Empty files deleted over 120 days ago from the recycle bins";
        startAt = "daily";
        serviceConfig = {
          Type = "oneshot";
          User = "sambayom";
        };
        # One `find` per bin: without a path it would search from `/`.
        script =
          lib.concatMapStrings (bin: ''
            find ${lib.escapeShellArg bin} -mindepth 1 -ctime +120 \( ! -type d -o -empty \) -delete
          '')
          recycleBins;
      };
    vsftpd = needsBulkPool;
  };

  # ── Users ───────────────────────────────────────────────────────────────
  # IDs match the files already on the data disks.
  # Passwords: nas-credentials.nix.
  users.groups.users.gid = 100;
  users.users.sambayom = {
    uid = 1001;
    group = "users";
    isSystemUser = true;
  };
  users.users.ftpyom = {
    uid = 1002;
    group = "users";
    isSystemUser = true; # Do not create a home directory
  };

  # ── NFS ─────────────────────────────────────────────────────────────────
  services.nfs.server = {
    enable = true;
    nproc = 16;
    # Fixed NFSv3 side-service ports so the firewall can allow them.
    statdPort = 4000;
    lockdPort = 4001;
    mountdPort = 4002;
    exports = ''
      ${mkNfsExport swarmDataDir k3sClients ",mountpoint"}
      ${mkNfsExport nasYomDir (k3sClients ++ [videoRecorderIp]) ",mountpoint=${sharedDataDir}"}
      ${mkNfsExport kubernetesConfigsDir k3sClients ",mountpoint=${kubernetesDir}"}
      ${mkNfsExport kubernetesDataDir k3sClients ",mountpoint=${kubernetesDir}"}
    '';
  };

  # ── SMB / Time Machine ──────────────────────────────────────────────────
  services.avahi = {
    enable = true;
    # 5353 is opened per interface above.
    openFirewall = false;
    settings = {
      server = {
        # Time Machine clients look the server up by this name.
        host-name = shareName;
        allow-interfaces = ["vmbr0"];
      };
      publish = {
        disable-publishing = false;
        disable-user-service-publishing = false;
        publish-addresses = true;
      };
    };
    extraServiceFiles = {
      smb = ''
        <?xml version="1.0" standalone='no'?><!--*-nxml-*-->
        <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
        <service-group>
          <name replace-wildcards="yes">%h</name>

          <service>
            <type>_adisk._tcp</type>
            <port>445</port>
            <txt-record>sys=adVF=0x100</txt-record>
            <txt-record>dk0=adVN=TimeMachine,adVF=0x82</txt-record>
          </service>

          <service>
            <type>_smb._tcp</type>
            <port>445</port>
          </service>

          <service>
            <type>_device-info._tcp</type>
            <port>0</port>
            <txt-record>model=RackMac</txt-record>
          </service>

          <service>
            <type>_timemachine._tcp</type>
            <port>445</port>
          </service>
        </service-group>
      '';
    };
  };

  services.samba = {
    enable = true;
    winbindd.enable = false;
    settings = {
      global = {
        "workgroup" = "WORKGROUP";
        "netbios name" = shareName;
        "server string" = "%h server";
        "dns proxy" = "no";
        "security" = "user";
        "logging" = "syslog";
        "socket options" = "TCP_NODELAY IPTOS_LOWDELAY";
        "load printers" = "no";
        "disable spoolss" = "yes";
        "printing" = "bsd";
        "printcap name" = "/dev/null";
        "unix extensions" = "no";
        # Permissions
        "create mask" = "0660";
        "force create mode" = "0660";
        "directory mask" = "0770";
        "force directory mode" = "0770";
        #
        "use sendfile" = "yes";
        "aio read size" = "16384";
        "aio write size" = "16384";
        # Apple specific config options
        "vfs objects" = "catia fruit streams_xattr";
        "fruit:aapl" = "yes";
        "fruit:model" = "RackMac"; # https://askubuntu.com/a/1379614
        "fruit:encoding" = "native";
        "fruit:metadata" = "stream";
        "spotlight backend" = "noindex";
        # Extra options
        "min receivefile size" = "16384";
        "max connections" = "65535";
        "max open files" = "65535";
        "server min protocol" = "SMB3_02"; # For iOS
        "acl allow execute always" = "yes";
      };

      "TimeMachine" = {
        "comment" = "TimeMachine backups";
        "path" = timeMachineDir;
        "read only" = "no";
        "valid users" = "sambayom";
        "inherit acls" = "yes";
        "store dos attributes" = "no";
        "vfs objects" = "catia fruit streams_xattr";
        "fruit:time machine" = "yes";
        # Just under the 5T quota on the dataset.
        "fruit:time machine max size" = "5000 G";
        # Permissions
        "force group" = "users";
        "create mask" = "0664";
        "force create mode" = "0664";
        "directory mask" = "0775";
        "force directory mode" = "0775";
        "hide special files" = "yes";
      };

      "Jellyfin" =
        recycle
        // {
          "comment" = "Plex is not viable";
          "path" = jellyfinDir;
          "read only" = "no";
          "inherit acls" = "yes";
          "store dos attributes" = "no";
          # Permissions
          "create mask" = "0660";
          "force create mode" = "0660";
          "directory mask" = "0770";
          "force directory mode" = "0770";
          "hide special files" = "yes";
          "force group" = "users";
        };

      "Games" =
        recycle
        // {
          "comment" = "Games & Windows";
          "path" = gamesDir;
          "read only" = "no";
          "inherit acls" = "yes";
          "inherit permissions" = "yes";
          # Permissions
          "create mask" = "0664";
          "force create mode" = "0664";
          "directory mask" = "0775";
          "force directory mode" = "0775";
          "hide special files" = "yes";
          "force group" = "users";
        };

      "SharedData" =
        recycle
        // {
          "comment" = "Main";
          "path" = sharedDataDir;
          "read only" = "no";
          "inherit acls" = "yes";
          "inherit permissions" = "yes";
          # Permissions
          "create mask" = "0660";
          "force create mode" = "0660";
          "directory mask" = "0770";
          "force directory mode" = "0770";
          "hide special files" = "yes";
          "force group" = "users";
        };
    };
  };
  # For Windows
  services.samba-wsdd = {
    enable = true;
    hostname = shareName;
  };

  # ── FTP (Sony camera transfers) ─────────────────────────────────────────
  security.pam.services.vsftpd.enable = true;
  services.vsftpd = {
    enable = true;
    localRoot = nasYomFtpDir;
    writeEnable = true;
    localUsers = true;
    chrootlocalUser = true;
    allowWriteableChroot = true;
    anonymousUploadEnable = false;
    # See http://vsftpd.beasts.org/vsftpd_conf.html for options
    extraConfig = ''
      listen_port=2020
      ftp_data_port=2121
      local_umask=007
      use_localtime=YES
      xferlog_enable=YES
      connect_from_port_20=YES
      pasv_min_port=10000
      pasv_max_port=10100
    '';
  };
}
