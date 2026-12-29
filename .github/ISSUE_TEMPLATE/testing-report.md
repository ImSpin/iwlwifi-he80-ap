---
name: Testing Report
about: Share test results from another Intel wireless card, kernel, region, or 6 GHz experiment
title: "[Testing] "
labels: testing-report
assignees: ''
---

## Hardware & Software

- **Laptop / Motherboard & CPU:**
- **Wireless card & PCI IDs** (`lspci -nnk | grep -iA3 network`):
- **Distro & kernel** (`uname -r`):
- **`wpa_supplicant` version** (`wpa_supplicant -v | head -n 1`):
- **Client device & Wi-Fi generation** (e.g., Wi-Fi 6, Wi-Fi 6E, Wi-Fi 7):

## AP Settings Tested

- **`country`:**
- **`frequency` (MHz):**
- **`vht_center_freq1` (MHz):**
- **`key_mgmt`:** (e.g., `WPA-PSK` or `SAE` with `ieee80211w=2` for 6 GHz)

## Result

- [ ] `AP-ENABLED` reached
- [ ] Client connected and received DHCP lease
- [ ] Internet / DNS working through routed uplink
- **Measured speed (optional):**

## Output & Logs

Paste relevant lines from `iw dev <iface> info`, `iw dev <iface> station dump`, and `/tmp/wpa-ap-temp.log` (remove any passphrase or private SSID first):

```text

```
