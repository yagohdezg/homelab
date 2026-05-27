{
  description = "Homelab configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-25.11";
    nixos-hardware.url = "github:NixOS/nixos-hardware";
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixpkgs-unstable, nixos-hardware, deploy-rs, ... }: {
    nixosConfigurations = {
      server = nixpkgs-unstable.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [ ./homelab/server/configuration.nix ];
      };
      rpi = nixpkgs-unstable.lib.nixosSystem {
        system = "aarch64-linux";
        modules = [
          nixos-hardware.nixosModules.raspberry-pi-4
          ./homelab/rpi/configuration.nix
        ];
      };
    };

    deploy.nodes = {
      server = {
        hostname = "192.0.2.2";
        sshUser = "server";
        build = "remote";
        profiles.system = {
          user = "root";
          sshUser = "server";
          path = deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.server;
        };
      };
      rpi = {
        hostname = "192.0.2.1";
        sshUser = "rpi";
        build = "remote";
        profiles.system = {
          user = "root";
          sshUser = "rpi";
          path = deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.rpi;
        };
      };
    };

    apps.x86_64-linux.deploy-rs = deploy-rs.apps.x86_64-linux.deploy-rs;
    packages.x86_64-linux.deploy-rs = deploy-rs.packages.x86_64-linux.deploy-rs;
  };
}
