#!/bin/bash
if [ "$#" -lt 2 ]; then
    echo "Usage: $0 --target TARGET [--features FEATURES]"
    exit 1
fi

target=$2

uv run $(dirname $0)/deploy.py --features "$4"
# ssh $2 -t "nixos-generate-config --show-hardware-config" > $(dirname $0)/../rendered/hardware-configuration.nix
# sudo nixos-rebuild -I nixos-config=./rendered/configuration.nix --build-host $target --target-host $target --use-remote-sudo switch
