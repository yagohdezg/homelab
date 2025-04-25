ACCOUNT="REDACTED_MULLVAD_ACCOUNT"
devices=$(mullvad account list-devices --account "$ACCOUNT")

if [ $(echo "$devices" | wc -l) -ge 6 ]; then
    echo "Delete old devices from account to make room for new ones" 
    exit 1
fi

mullvad account login "$ACCOUNT"
mullvad lan set allow
mullvad relay set location es mad
mullvad connect
mullvad auto-connect set on
