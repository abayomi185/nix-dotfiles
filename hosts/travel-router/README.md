# travel-router

Raspberry Pi 4B running NixOS as a portable travel router, GL.iNet style.
It joins hotel/cafe WiFi (or ethernet), runs its own 2.4 GHz AP, NATs AP
clients out the uplink, and can tunnel them to the YHLD-VPSR1 WireGuard hub.

```
hotel WiFi → wlan-up (AWUS036ACS) ┐
hotel ethernet → eth0 ────────────┴→ Pi (NAT) → wlan-ap (onboard) → devices
                                      └→ wg-split / wg-full → YHLD-VPSR1 hub
```

| Piece | Owner |
| --- | --- |
| `wlan-up`, `eth0`, `wg-split`, `wg-full` | NetworkManager |
| `wlan-ap` (AP, `172.31.250.0/24`) | hostapd + dnsmasq |
| UI | Cockpit, `https://travel-router` (or `https://travel-router.internal.yomitosh.media`, `https://172.31.250.1`) |

## Hardware

- Raspberry Pi 4B; onboard CYW43455 (`brcmfmac`) is the AP
- ALFA AWUS036ACS (RTL8811AU, USB 2.0), the uplink client; in a USB 2.0
  port (black). Pi 4 USB shares 1200 mA; the adapter peaks at ~500 mA
- SD card 16 GB+

Radio roles: the onboard radio is fine for a room (~7–8 clients on stock
firmware). It does one band at a time: 2.4 GHz, as the Kawe e-reader has no
5 GHz. In-kernel `rtw88_8821au` (mainline
from 6.13) has open AP-mode bugs ([lwfinger/rtw88#450][rtw88-ap]) but works
as a client, and its external antenna helps with weak hotel WiFi.

Interfaces are renamed by driver (`systemd.network.links`), so `wlan-ap`
and `wlan-up` don't swap between boots.

## Use (phone)

1. Join the `Airport-Travel` WiFi, open `https://travel-router` (self-signed
   cert), log in as `yomi`. Turn on administrative access to change
   networks.
2. **Networking → Wi-Fi** (`wlan-up`): pick the hotel network.
   Ethernet is picked up automatically.
3. Captive portal: the phone shows it as usual, because portal traffic
   goes straight out the uplink on split tunnel. One login covers every
   device, as the hotel only sees the Pi. No popup: open
   `http://neverssl.com`.
4. **Networking**, VPN interfaces (one up at a time; turning one on turns
   the other off):
   - **`wg-split`, "VPN: home only"** (default, autoconnects): only
     `10.13.13.0/24` and home's Infra, Main and IoT (`10.1.5.0/24`,
     `10.1.10.0/24`, `10.1.50.0/24`) go through the tunnel.
     `*.internal.yomitosh.media` and `*.local.yomitosh.media` resolve through
     home DNS. If a hotel uses the same subnets and its login page or DNS
     fails, turn `wg-split` off.
   - **`wg-full`, "VPN: everything"**: all traffic exits via the hub; DNS
     goes only to the hub. Kill switch: AP traffic can only leave via
     `wg-full`, even if the tunnel drops or is turned off. Turn on
     `wg-split` to lift it, e.g. to pass a captive portal, then switch back.
     A reboot comes back on split.

Hotels that block UDP break WireGuard; browsing still works on split.

Dropped hotel WiFi: NetworkManager keeps retrying saved networks and checks
each uplink for internet (`nmcheck.gnome.org`), preferring one that has it.
Each network sees a random MAC, stable per network so portals remember
the Pi.

## History

Cockpit shows live metrics only (its history needs PCP, which nixpkgs doesn't
package). The home firewall's Prometheus scrapes the Pi every minute over the
VPN and keeps 90 days: Grafana, dashboard "Travel router",
`http://firewall.internal.yomitosh.media:3000`. Gaps mean the Pi was off or its
VPN was down.

## Configuration knobs

`hosts/travel-router/configuration.nix`:

- **SSID / channel / country**: `services.hostapd.radios.wlan-ap`.
  `"Airport-Travel"`, 2.4 GHz channel 1, `"GB"`. Use channel 1, 6 or 11. On
  5 GHz, keep to non-DFS channels (36–48): AP mode fails on the others.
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

1. Plug in the adapter and ethernet (any DHCP network), power on. The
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
ssh root@172.31.250.1 "ip -br link; systemctl status hostapd dnsmasq"
ssh root@172.31.250.1 "nmcli device; nmcli connection"
```

## Known limitations

- `rtw88_8821au` client mode has stall reports
  ([lwfinger/rtw88#457][rtw88-stall]); soak-test before travelling.
- Cockpit's Wi-Fi dialog handles open and WPA-Personal networks, not
  WPA-Enterprise.
- Eval warns that a wireless interface is used for both client and AP. It
  is a false positive: NetworkManager drives `wpa_supplicant` over D-Bus
  and leaves `wlan-ap` unmanaged.

[rtw88-ap]: https://github.com/lwfinger/rtw88/issues/450
[rtw88-stall]: https://github.com/lwfinger/rtw88/issues/457
