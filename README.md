# iwlwifi-he80-ap

5 GHz 80 MHz Wi-Fi 6 (`HE80`) AP toggle for Intel AX211 / `iwlwifi` on Linux—bypasses `hostapd` `NO-IR` blocks via `wpa_supplicant` without kernel patches.

## Tested Environment

- **Hardware:** Dell Latitude 5430 (`i5-1245U`), Intel Wi-Fi 6E AX211 `160MHz` (`8086:51f0` / subsystem `8086:4090`, `Garfield Peak` CNVio2)
- **OS & Kernel:** CachyOS (`Linux 7.4.0-6-cachyos`)
- **Packages:** `wpa_supplicant v2.12.2`, `dnsmasq`, `nftables`, `iw`, `iproute2`, `NetworkManager` (`nmcli`), `fish`
- **Observed Throughput:** 568 Mbps down / 480 Mbps up on a 2x2 5 GHz Wi-Fi 6 client (`channel 36`, `80 MHz`)

## Repository Files

- `ap-toggle.fish` — Standalone Fish function for starting and stopping the AP
- `config.fish.example` — Sample config for `~/.config/ap-toggle/config.fish`
- `ap-toggle.desktop.example` — Optional desktop launcher template (`Terminal=true` for `sudo`)
- `README.md`, `LICENSE` (MIT), `.gitignore`

## Why Stock `hostapd` Fails

- **Location-Aware Regulatory (LAR):** Intel's `iwlwifi` firmware marks `phy#0` as `self-managed` and flags 5 GHz channels `NO-IR` whenever an interface resets into AP mode.
- **Channel check order:** Stock `hostapd` inspects channel flags before scanning, hits `Frequency 5180 (primary) not allowed for AP mode, flags: 0x71853 NO-IR`, and exits with `Could not select hw_mode and channel. (-3)`.
- **6 GHz boundary (untested):** Although `wpa_supplicant` with `country=US` logs `Channel list changed: 6 GHz was enabled` when refreshing the regulatory list, standalone 6 GHz AP broadcasting was **not tested**. Band 4 (`5955–7115 MHz`) remains flagged `(no IR)` / `PASSIVE-SCAN` (`IR-CONCURRENT`) in Intel's firmware, 6 GHz requires WPA3-SAE (`key_mgmt=SAE` and `ieee80211w=2`) rather than this script's WPA2-PSK config, and Wi-Fi 6 (non-6E) clients cannot scan or tune to 6 GHz.

## How This Works Around It

1. **`wpa_supplicant` AP mode (`mode=2`):** Running `wpa_supplicant` with `mode=2` and `country=US` triggers `CTRL-EVENT-REGDOM-CHANGE` (`init=DRIVER`) and completes `HT_SCAN` before starting the AP, unlocking channel `36` (`5180 MHz`) at `80 MHz` (`center1: 5210 MHz`) with `HE` (`802.11ax`).
2. **Isolated control socket:** `ctrl_interface=/run/wpa_supplicant_ap` avoids colliding with NetworkManager's system `wpa_supplicant` socket at `/run/wpa_supplicant/<iface>`.
3. **Routed NAT instead of Layer-2 bridging:** When upstream switches drop DHCP requests from secondary MAC addresses on a bridge, serving `10.42.0.1/24` with IPv4 forwarding and `nftables` masquerading (`inet ap_router`) lets all client traffic exit under the host's MAC.
4. **Auto-detected interfaces & DNS:** Detects the wireless device via `iw dev`, selects the lowest-metric non-Wi-Fi IPv4 default route from `ip -4 route show default`, and reads its DNS server from `resolvectl dns` (falling back to `8.8.8.8,1.1.1.1`).
5. **No port `53` conflict:** `dnsmasq` runs with `--port=0` so it handles DHCP (`10.42.0.10–10.42.0.100`) and hands out the upstream DNS IP without colliding with `systemd-resolved`.

## Installation

1. Copy `ap-toggle.fish` and `config.fish.example` into place:

```fish
mkdir -p ~/.config/fish/functions ~/.config/ap-toggle
cp ap-toggle.fish ~/.config/fish/functions/ap-toggle.fish
cp config.fish.example ~/.config/ap-toggle/config.fish
chmod 600 ~/.config/ap-toggle/config.fish
```

2. Edit `~/.config/ap-toggle/config.fish` to set `AP_TOGGLE_SSID` and `AP_TOGGLE_PSK` (8–63 characters).

3. *(Optional)* Install the desktop launcher:

```fish
cp ap-toggle.desktop.example ~/.local/share/applications/ap-toggle.desktop
```

4. If `ufw` is active, add one-time rules allowing DHCP and DNS input on your Wi-Fi interface (replace `wlan0` if different):

```fish
sudo ufw allow in on wlan0 to any port 67 proto udp
sudo ufw allow in on wlan0 to any port 53
```

Route rules between the Wi-Fi interface and the active uplink are added and removed automatically by `ap-toggle`.

## Optional Environment Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `AP_TOGGLE_PSK` | *(required)* | WPA2 passphrase (8–63 characters) |
| `AP_TOGGLE_SSID` | `SpaceBridge` | Broadcast network name |
| `AP_TOGGLE_COUNTRY` | `US` | Regulatory country code |
| `AP_TOGGLE_FREQ` | `5180` | Primary 5 GHz frequency in MHz (`5180` = ch `36`, `5745` = ch `149`) |
| `AP_TOGGLE_CENTER_FREQ1` | `5210` | 80 MHz center frequency (`5210` for ch `36`, `5775` for ch `149`) |
| `AP_TOGGLE_WIFI` | *(auto)* | Override wireless interface name |

## Usage & Verification

Toggle the AP on or off:

```fish
ap-toggle
```

Verify active AP mode, channel width, and negotiated client rates:

```fish
iw dev
iw dev wlan0 info
iw dev wlan0 station dump
sudo tail -n 20 /tmp/wpa-ap-temp.log
```

Expected radio state: `type AP`, `channel 36 (5180 MHz), width: 80 MHz, center1: 5210 MHz`, and `HE-MCS` entries under `station dump`.

## Troubleshooting Common `iwlwifi` & `dnsmasq` Errors

### `iwlwifi` / `wpa_supplicant` Errors

- **`Frequency 5180 (primary) not allowed for AP mode, flags: ... NO-IR`:** Intel's self-managed LAR firmware has not unlocked UNII-1 (`5180 MHz`) yet, or no nearby 5 GHz country beacon has been heard. Toggle `ap-toggle` off, let NetworkManager scan briefly (`sudo nmcli device wifi rescan`), and start `ap-toggle` again. If channel `36` stays locked or crowded, test UNII-3 by setting `AP_TOGGLE_FREQ=5745` and `AP_TOGGLE_CENTER_FREQ1=5775`.
- **`ctrl_iface exists and seems to be in use - cannot override it`:** Either `ctrl_interface` pointed at NetworkManager's `/run/wpa_supplicant` socket or a stale socket remains in `/run/wpa_supplicant_ap/<iface>`. Keep `ctrl_interface=/run/wpa_supplicant_ap` and remove `/run/wpa_supplicant_ap/<iface>` before restarting.
- **`AP-STA-POSSIBLE-PSK-MISMATCH` in `/tmp/wpa-ap-temp.log`:** The client cached an older passphrase for the SSID. Tap **Forget** on the client device and rejoin using the current `AP_TOGGLE_PSK`.
- **`iw dev <iface> info` stays in `type managed` or drops back to `20 MHz`:** Confirm `sudo nmcli device set <iface> managed no` ran before `wpa_supplicant`, inspect `/tmp/wpa-ap-temp.log` for rejected width options, and verify `ht40=1`, `vht=1`, `max_oper_chwidth=1`, `vht_center_freq1=...`, and `he=1` are present inside `network={ ... }`.

### `dnsmasq` / DHCP / DNS Errors

- **`failed to create listening socket for port 53: Address already in use`:** `systemd-resolved` already owns port `53`. Keep `--port=0` in the `dnsmasq` command so `dnsmasq` only serves DHCP and hands out the upstream DNS server via `--dhcp-option=option:dns-server,...`.
- **`failed to bind DHCP server socket: Address already in use`:** A leftover `dnsmasq` process from an earlier run is still bound to UDP port `67` on `10.42.0.1`. Kill it with `sudo pkill -f /tmp/dnsmasq-ap-temp.pid`, delete `/tmp/dnsmasq-ap-temp.pid`, and run `ap-toggle` again.
- **Client completes WPA2 handshake then disconnects immediately (no IP):** `ufw` or another firewall is dropping UDP port `67` on the Wi-Fi interface. Confirm `sudo ufw allow in on <iface> to any port 67 proto udp` is enabled and watch live leases with `sudo tcpdump -eni <iface> port 67 or port 68`.
- **Client gets `10.42.0.x` ("Connected without internet"):** Upstream networks often filter public DNS (`1.1.1.1` / `8.8.8.8`) and only answer their internal resolver. Check `resolvectl dns <uplink>` to verify the IP passed to `dnsmasq`, and set Private DNS (DNS-over-TLS) on the client to **Off** or **Automatic** if port `853` is blocked.

## Contributing / Testing Reports

Reports from other Intel wireless cards (such as AX200, AX201, AX210, or BE200), regulatory regions, and Wi-Fi 6E/7 client devices are welcome via GitHub Issues or pull requests.

When opening a testing report, include:

- **Wireless card & PCI IDs:** `lspci -nnk | grep -iA3 network`
- **Kernel & `wpa_supplicant` version:** `uname -r` and `wpa_supplicant -v | head -n 1`
- **Regulatory domain & channel tested:** `country=...`, `frequency=...`, `vht_center_freq1=...`
- **Observed AP state:** Relevant lines from `iw dev <iface> info` and `/tmp/wpa-ap-temp.log` (scrub any passphrase or SSID you do not want public)

If you have a Wi-Fi 6E or Wi-Fi 7 client and want to test whether `iwlwifi` allows a standalone 6 GHz AP in your region, test with `frequency=5975` (PSC channel `5`), `key_mgmt=SAE`, and `ieee80211w=2` in place of `key_mgmt=WPA-PSK`, then share whether `AP-ENABLED` succeeds or gets blocked by `NO-IR` / `IR-CONCURRENT`.
