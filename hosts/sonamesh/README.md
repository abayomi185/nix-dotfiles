# SonaMesh VM audio services

The VM runs the SonaMesh routes in `configuration.nix`, the AirPlay 2 receiver in
`airplay.nix` and the Soloist Spotify Connect receiver in `spotify.nix`. All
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

Spotify streams from its servers, so the phone's own audio stays local. Soloist is
Spotify's own receiver; librespot can no longer get audio keys. Its build expires
after 90 days and may not be redistributed, so the unit downloads the latest from
Spotify's CDN on every start and keeps the last one if that fails. It runs through
the Nix glibc loader, without nix-ld. The API key comes from nix-secrets
(`hosts/sonamesh`). Soloist runs its own mDNS responder, and its Connect endpoint
listens on a random ephemeral port.

Gamebox is an optional client. Its microphone route uses its DHCP hostname;
the receivers and the other routes do not depend on it being online. The Mac
capture destinations retain their deployed IPs.

## Check the services

Run on the VM as root:

```sh
systemctl status container@airplay
nixos-container run airplay -- systemctl status nqptp shairport-sync
systemctl --user --machine=sonamesh@.host status soloist.service
avahi-browse -rt _airplay._tcp
avahi-browse -rt _spotify-connect._tcp
runuser -u sonamesh -- env XDG_RUNTIME_DIR=/run/user/1000 pw-link -l
```

If restarting PipeWire manually, also restart its clients so they reconnect:

```sh
systemctl --user --machine=sonamesh@.host restart 'sonamesh-*.service' soloist.service
systemctl restart container@airplay
```
