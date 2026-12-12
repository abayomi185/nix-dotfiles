# SonaMesh VM audio services

The VM runs the SonaMesh routes in `configuration.nix`, the AirPlay 2 receiver in
`airplay.nix` and the librespot Spotify Connect receiver in `spotify.nix`. All
play through the lingering `sonamesh` user's PipeWire session. The SonaMesh input
is pinned to the version deployed with the AES67 route.

Both receivers appear as **SonaMesh Speakers** and play into `sonamesh.airplay`,
which maps FL/FR to UMC1820 AUX0/AUX1. PipeWire mixes this with SonaMesh playback
on that pair.

## AirPlay 2

AirPlay 2's NQPTP needs UDP 319/320, which the AES67 ptp4l grandmaster holds on
`eth0`. Shairport Sync, NQPTP and their own Avahi therefore run in the `airplay`
NixOS container, which owns the VM's second NIC (`eth1`, DHCP on `vmbr0`). Both
PTP daemons are unicast-only, so they do not see each other. The container
bind-mounts `/run/user/1000` and runs Shairport Sync as uid 1000 to reach the
host PipeWire socket. Its firewall is off: AirPlay 2 opens dynamic ports. Avahi
there is IPv4-only, since IPv6 adverts break clients on other subnets.

## Spotify Connect

Spotify streams from its servers, so the phone's own audio stays local. Avahi on
the VM handles discovery; the Connect handshake uses TCP 5001.

Gamebox is an optional client. Its microphone route uses its DHCP hostname;
the receivers and the other routes do not depend on it being online. The Mac
capture destinations retain their deployed IPs.

## Check the services

Run on the VM as root:

```sh
systemctl status container@airplay
nixos-container run airplay -- systemctl status nqptp shairport-sync
systemctl --user --machine=sonamesh@.host status librespot.service
avahi-browse -rt _airplay._tcp
avahi-browse -rt _spotify-connect._tcp
runuser -u sonamesh -- env XDG_RUNTIME_DIR=/run/user/1000 pw-link -l
```

If restarting PipeWire manually, also restart the existing SonaMesh clients so
they reconnect, and the AirPlay container. librespot follows PipeWire restarts
automatically.

```sh
systemctl --user --machine=sonamesh@.host restart 'sonamesh-*.service'
systemctl restart container@airplay
```
