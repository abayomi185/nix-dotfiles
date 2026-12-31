# travel-router

Raspberry Pi 4B running NixOS as a portable travel router, GL.iNet style.
It joins hotel/cafe WiFi (or ethernet), runs its own 2.4 and 5 GHz AP, NATs AP
clients out the uplink, and can tunnel them to the YHLD-VPSR1 WireGuard hub.

```
hotel WiFi → wlan-up (USB) ┐                    ┌ wlan-ap (onboard, 5 GHz) ┐
hotel ethernet → eth0 ─────┴→ Pi (NAT) → br-ap ─┴ wlan-ap2g (USB, 2.4 GHz) ┴→ devices
                               └→ wg-split / wg-full → YHLD-VPSR1 hub
```

| Piece | Owner |
| --- | --- |
| `wlan-up`, `eth0`, `wg-split`, `wg-full` | NetworkManager |
| `br-ap` (`172.31.250.0/24`): `wlan-ap`, `wlan-ap2g` | `hostapd`, `hostapd-2g`, dnsmasq |
| UI | Cockpit, `https://travel-router` (or `https://travel-router.internal.yomitosh.media`, `https://172.31.250.1`) |

## Hardware

- Raspberry Pi 4B Rev 1.1 with a 5.1 V, 3 A supply. On a weak one, USB
  adapters drop off; `vcgencmd get_throttled` should print `0x0`. This revision
  gets no power through e-marked USB-C cables
- 2× TP-Link Archer T3U Nano (RTL8812BU, USB 2.0). Pi 4 USB shares 1200 mA
- Spare uplink for weak hotel WiFi: ALFA AWUS036ACS (RTL8811AU, external
  antenna)
- SD card 16 GB+

A radio does one band at a time, so each has one job, set by where it is
plugged in (`systemd.network.links`):

| Radio | Name | Job |
| --- | --- | --- |
| Onboard CYW43455 (`brcmfmac`) | `wlan-ap` | 5 GHz AP, ~7–8 clients on stock firmware |
| Adapter in USB port `1-1.1` (`lsusb -t`), in the blue stack | `wlan-ap2g` | 2.4 GHz AP, for devices without 5 GHz |
| Adapter in any other port; the black stack leaves room | `wlan-up` | uplink |

Use the T3U Nano for the AP: the ALFA's `rtw88_8821au` has open AP-mode bugs
([lwfinger/rtw88#450][rtw88-ap]). It replaces the uplink Nano with no config
change. Without the AP adapter, 5 GHz still runs.

## Use (phone)

1. Join the `Airport-Travel` WiFi, open `https://travel-router` (self-signed
   cert), log in as `yomi`. Turn on administrative access to change
   networks.
2. **Networking → Wi-Fi** (`wlan-up`): pick the hotel network.
   Ethernet is picked up automatically.
3. Captive portal: wait about 30 seconds after joining, then open
   `http://neverssl.com` if the phone doesn't show it by itself. One login
   covers every device, as the hotel only sees the Pi. Still nothing: turn
   `wg-split` off (step 4), log in, turn it back on.
4. **Networking**, VPN interfaces (one up at a time; turning one on turns
   the other off):
   - **`wg-split`, "VPN: home only"** (default, autoconnects): only
     `10.13.13.0/24`, home's Infra, Main and IoT (`10.1.5.0/24`,
     `10.1.10.0/24`, `10.1.50.0/24`) and DNS lookups go through the tunnel.
     `*.internal.yomitosh.media` and `*.local.yomitosh.media` resolve through
     home DNS. The hotel still sees the addresses devices connect to, and the
     lookups of any device or browser set to its own DNS. While `ap-dns`
     can't resolve through the hub (portal not passed yet, WireGuard blocked,
     `wg-split` off), lookups go to the hotel's DNS.
   - **`wg-full`, "VPN: everything"**: all traffic exits via the hub; DNS
     goes only to the hub. Kill switch: AP traffic, DNS lookups included, can
     only leave via `wg-full`, even if the tunnel drops or is turned off. Turn
     on `wg-split` to lift it, e.g. to pass a captive portal, then switch back.
     A reboot comes back on split.

Split keeps devices online, full keeps them private: use full on networks you
don't trust.

Dropped hotel WiFi: NetworkManager keeps retrying saved networks and checks
each uplink for internet (`nmcheck.gnome.org`), preferring one that has it.
Each network sees a random MAC, stable per network so portals remember
the Pi.

## History

Cockpit shows live metrics only (its history needs PCP, which nixpkgs doesn't
package). The home firewall's Prometheus scrapes the Pi every minute over the
VPN and keeps 90 days: Grafana, dashboard "Travel router",
<https://grafana.local.yomitosh.media>, or
<http://firewall.internal.yomitosh.media:3000> if k3s is down. Gaps mean the Pi
was off or its VPN was down.

## Configuration knobs

`hosts/travel-router/configuration.nix`:

- **SSID**: the `ssid` binding at the top, `"Airport-Travel"` on both bands.
- **5 GHz channel**: `services.hostapd.radios.wlan-ap`, 36. Use 36 or
  44: `HT40+` needs the channel above, and AP mode fails on DFS channels.
- **2.4 GHz channel**: the `hostapd-2g.conf` template, 1. Use 1, 6 or 11.
- **AP subnet**: the `ap` binding at the top. Uncommon range so it doesn't
  clash with hotel networks.
- **Split tunnel subnets**: `allowedIPs` of `vpn-split`. Keep in step with the
  home firewall's `wg_allowed_dst`.
- **WireGuard peer**: `travel-router` (`10.13.13.20`) in nix-secrets
  `shared/wireguard.nix`; the hub picks it up on its next deploy.

## Secrets

`secrets.enc.yaml` (sops; the Pi decrypts with `/root/.ssh/id_ed25519`):

| Key | Use |
| --- | --- |
| `hostapd/passphrase` | AP WPA2 passphrase |
| `users/yomi/hashedPassword` | Cockpit login (`mkpasswd -m yescrypt`); plaintext in nix-secrets `shared/travel-router.enc.yaml` |
| `wireguard/privateKey` | tunnel key; public key in nix-secrets |

## Build

Target is aarch64-linux, built under QEMU emulation on an x86_64 host
(`machine-learning` or `yhld-serv1`). **First build = 12+ hours** (the rpi4
vendor kernel is not in the NixOS binary cache). Later rebuilds are
incremental.

### Emulation host setup

`machine-learning` is an unprivileged LXC container; it shares the host
kernel but can't register binfmt formats itself.

**NixOS host:**

```nix
boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
```

**Debian/Ubuntu host:**

```bash
apt install -y qemu-user-static binfmt-support
update-binfmts --enable qemu-aarch64
```

On `machine-learning`, add aarch64 so no flag is needed:

```bash
echo 'extra-platforms = aarch64-linux' | sudo tee -a /etc/nix/nix.conf
sudo systemctl restart nix-daemon
```

### Build command

```bash
nix build .#nixosConfigurations.travel-router.config.system.build.sdImage
# without the nix.conf setting:
#   ... --extra-platforms aarch64-linux
```

Image: `result/sd-image/nixos-image-rpi4-uboot.img` (uncompressed, ~2 GB).

Once the Pi is running, it can build its own kernel (~20 min instead of
12+ hours) as a remote builder:

```nix
nix.buildMachines = [{
  hostName = "travel-router.local";
  sshUser = "root";
  systems = [ "aarch64-linux" ];
  maxJobs = 4;
  speedFactor = 4;
}];
nix.distributedBuilds = true;
```

## Flash

Raw `.img`; Raspberry Pi Imager (Use Custom), balenaEtcher, or
`sudo dd if=result/sd-image/nixos-image-rpi4-uboot.img of=/dev/rdiskN bs=4M status=progress conv=fsync`.
The root partition expands on first boot.

## First boot

1. Plug in the USB adapters and ethernet (any DHCP network), power on. The
   first boot resizes root and reboots.
2. Copy the SOPS key so secrets decrypt (`<ip>`: the Pi's ethernet IP
   from the DHCP leases, or `travel-router.local`), then deploy:

   ```bash
   ssh root@<ip> "install -d -m 700 /root/.ssh"
   scp ~/.ssh/<key> root@<ip>:/root/.ssh/id_ed25519
   ssh root@<ip> "chmod 600 /root/.ssh/id_ed25519"
   nixos-rebuild switch --flake .#travel-router --target-host root@<ip>
   ```

The AP and tunnel need decrypted secrets, so the first boot is over
ethernet. SSH is key-only and open on every interface.

## Remote rebuilds

```bash
nixos-rebuild switch --flake .#travel-router \
  --target-host root@10.13.13.20   # or root@172.31.250.1 on the AP
```

## Verify

```bash
ssh root@172.31.250.1 "ip -br link; systemctl status hostapd hostapd-2g dnsmasq"
ssh root@172.31.250.1 "nmcli device; nmcli connection"
```

## Known limitations

- `rtw88_8821au` (the ALFA) has client-mode stall reports
  ([lwfinger/rtw88#457][rtw88-stall]); soak-test before travelling.
- The T3U Nano drops off USB as it wakes from idle, until a reboot, so
  `wlan-up-awake` keeps the uplink adapter awake.
- Cockpit's Wi-Fi dialog handles open and WPA-Personal networks, not
  WPA-Enterprise.
- Eval warns that a wireless interface is used for both client and AP. It
  is a false positive: NetworkManager drives `wpa_supplicant` over D-Bus
  and leaves the AP radios unmanaged.

[rtw88-ap]: https://github.com/lwfinger/rtw88/issues/450
[rtw88-stall]: https://github.com/lwfinger/rtw88/issues/457
