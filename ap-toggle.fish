function ap-toggle --description 'Toggle temporary 5 GHz 80 MHz Wi-Fi 6 AP'
    set -l conf /tmp/wpa-ap-temp.conf
    set -l pidfile /tmp/wpa-ap-temp.pid
    set -l logfile /tmp/wpa-ap-temp.log
    set -l dns_pid /tmp/dnsmasq-ap-temp.pid
    set -l inhibit_pid /tmp/inhibit-ap-temp.pid
    set -l uplink_file /tmp/wpa-ap-temp.uplink
    set -l wifi_file /tmp/wpa-ap-temp.wifi
    set -l user_cfg ~/.config/ap-toggle/config.fish

    if test -f $user_cfg
        source $user_cfg
    end

    set -l wifi "$AP_TOGGLE_WIFI"
    if test -z "$wifi" -a -f $wifi_file
        set wifi (cat $wifi_file)
    end
    if test -z "$wifi"
        set wifi (iw dev | awk '$1 == "Interface" { print $2; exit }')
    end
    if test -z "$wifi"
        echo "No wireless interface found."
        return 1
    end

    if test -f $pidfile; and sudo kill -0 (cat $pidfile) 2>/dev/null
        echo "Stopping Wi-Fi 6 AP..."
        sudo kill (cat $pidfile) 2>/dev/null
        test -f $dns_pid; and sudo kill (cat $dns_pid) 2>/dev/null
        test -f $inhibit_pid; and sudo kill (cat $inhibit_pid) 2>/dev/null
        if test -f $uplink_file
            set -l old_eth (cat $uplink_file)
            if command -q ufw; and test -n "$old_eth"
                sudo ufw delete route allow in on $wifi out on $old_eth >/dev/null 2>&1
                sudo ufw delete route allow in on $old_eth out on $wifi >/dev/null 2>&1
            end
        end
        sleep 0.5
        sudo rm -f $pidfile $dns_pid $inhibit_pid $conf $uplink_file $wifi_file /run/wpa_supplicant_ap/$wifi
        sudo nft delete table inet ap_router 2>/dev/null
        sudo ip addr flush dev $wifi 2>/dev/null
        sudo nmcli device set $wifi managed yes
        echo "Wi-Fi 6 AP stopped; normal networking restored."
        return 0
    end

    set -l ssid "SpaceBridge"
    if test -n "$AP_TOGGLE_SSID"
        set ssid "$AP_TOGGLE_SSID"
    end

    set -l country "US"
    if test -n "$AP_TOGGLE_COUNTRY"
        set country "$AP_TOGGLE_COUNTRY"
    end

    set -l freq "5180"
    if test -n "$AP_TOGGLE_FREQ"
        set freq "$AP_TOGGLE_FREQ"
    end

    set -l center_freq1 "5210"
    if test -n "$AP_TOGGLE_CENTER_FREQ1"
        set center_freq1 "$AP_TOGGLE_CENTER_FREQ1"
    end

    set -l psk "$AP_TOGGLE_PSK"
    if test (string length -- "$psk") -lt 8 -o (string length -- "$psk") -gt 63
        echo "Set AP_TOGGLE_PSK (8-63 characters) in ~/.config/ap-toggle/config.fish or the environment."
        return 1
    end

    set -l eth (ip -4 route show default | awk -v w="$wifi" '$0 ~ / dev / { for (i = 1; i <= NF; i++) if ($i == "dev" && $(i+1) != w) { print $(i+1); exit } }')
    if test -z "$eth"
        echo "No active non-Wi-Fi uplink interface found."
        return 1
    end

    echo "Starting 5 GHz 80 MHz Wi-Fi 6 AP ($ssid) on $wifi via $eth..."
    sudo -v; or return 1
    printf '%s\n' "$eth" > $uplink_file
    printf '%s\n' "$wifi" > $wifi_file
    sudo nmcli device set $wifi managed no
    sudo rm -f /run/wpa_supplicant_ap/$wifi

    set -l upstream_dns (resolvectl dns $eth 2>/dev/null | string match -r '\b(?:\d{1,3}\.){3}\d{1,3}\b' | string join ',')
    if test -z "$upstream_dns"
        set upstream_dns "8.8.8.8,1.1.1.1"
    end

    printf '%s\n'         'ctrl_interface=/run/wpa_supplicant_ap'         "country=$country"         'network={'         "    ssid=\"$ssid\""         '    mode=2'         "    frequency=$freq"         '    ht40=1'         '    vht=1'         '    max_oper_chwidth=1'         "    vht_center_freq1=$center_freq1"         '    he=1'         '    key_mgmt=WPA-PSK'         '    proto=RSN'         '    pairwise=CCMP'         '    group=CCMP'         "    psk=\"$psk\""         '}'         > $conf
    chmod 600 $conf

    if sudo wpa_supplicant -B -P $pidfile -i $wifi -c $conf -f $logfile
        sleep 2
        sudo chmod 644 $logfile 2>/dev/null
        if sudo kill -0 (cat $pidfile) 2>/dev/null
            sudo ip addr flush dev $wifi
            sudo ip addr add 10.42.0.1/24 dev $wifi
            sudo sysctl -qw net.ipv4.ip_forward=1
            sudo nft delete table inet ap_router 2>/dev/null
            sudo nft add table inet ap_router
            sudo nft "add chain inet ap_router forward { type filter hook forward priority filter - 10; policy accept; }"
            sudo nft "add rule inet ap_router forward iifname \"$wifi\" oifname \"$eth\" accept"
            sudo nft "add rule inet ap_router forward iifname \"$eth\" oifname \"$wifi\" ct state established,related accept"
            sudo nft "add chain inet ap_router postrouting { type nat hook postrouting priority srcnat; policy accept; }"
            sudo nft "add rule inet ap_router postrouting ip saddr 10.42.0.0/24 oifname \"$eth\" masquerade"
            if command -q ufw; and sudo ufw status 2>/dev/null | grep -q "Status: active"
                sudo ufw route allow in on $wifi out on $eth >/dev/null 2>&1
                sudo ufw route allow in on $eth out on $wifi >/dev/null 2>&1
            end
            sudo dnsmasq                 --port=0                 --interface=$wifi                 --bind-interfaces                 --except-interface=lo                 --listen-address=10.42.0.1                 --dhcp-range=10.42.0.10,10.42.0.100,12h                 --dhcp-option=option:router,10.42.0.1                 --dhcp-option=option:dns-server,$upstream_dns                 --pid-file=$dns_pid
            sudo systemd-inhibit                 --what=sleep:idle:handle-lid-switch                 --who="ap-toggle"                 --why="5 GHz Wi-Fi 6 AP active"                 --mode=block                 sleep infinity >/dev/null 2>&1 &
            printf '%s\n' $last_pid | sudo tee $inhibit_pid >/dev/null
            echo "Wi-Fi 6 AP running (SSID: $ssid, iface: $wifi, uplink: $eth, DNS: $upstream_dns). Run ap-toggle again to stop."
            return 0
        end
    end

    echo "wpa_supplicant failed to start; restoring normal networking:"
    sudo cat $logfile 2>/dev/null
    sudo rm -f $pidfile $dns_pid $inhibit_pid $conf $uplink_file $wifi_file /run/wpa_supplicant_ap/$wifi
    sudo nft delete table inet ap_router 2>/dev/null
    sudo nmcli device set $wifi managed yes
    return 1
end
