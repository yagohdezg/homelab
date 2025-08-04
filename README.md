Commands:

```bash
openssl passwd -6

# hardware config
ssh rpi@192.0.2.3 "nixos-generate-config --show-hardware-config" > homelab/rpi/hardware-configuration.nix

#update
sudo nixos-rebuild -I nixos-config=./homelab/server/configuration.nix --build-host server@192.0.2.2 --target-host server@192.0.2.2 --use-remote-sudo switch
sudo nixos-rebuild -I nixos-config=./homelab/rpi/configuration.nix --build-host rpi@192.0.2.1 --target-host rpi@192.0.2.1 --use-remote-sudo switch
```