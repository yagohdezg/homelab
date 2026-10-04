#!/run/current-system/sw/bin/bash
devices=$(/run/current-system/sw/bin/mullvad account list-devices --account "@account@")
if [ $? -ne 0 ]; then
    if [ $(echo "$devices" | wc -l) -ge 6 ]; then
        echo "Delete old devices from account to make room for new ones" 
        exit 1
    fi

    /run/current-system/sw/bin/mullvad account login "@account@"
fi

/run/current-system/sw/bin/mullvad lan set allow
/run/current-system/sw/bin/mullvad relay set location @relay@
# Kill switch: block all non-tunnel traffic while the VPN is down, so
# qbittorrent (and everything else) can never leak onto the physical NIC.
# LAN sharing stays allowed, so local/nginx access is unaffected.
/run/current-system/sw/bin/mullvad lockdown-mode set on
/run/current-system/sw/bin/mullvad connect
/run/current-system/sw/bin/mullvad auto-connect set on
