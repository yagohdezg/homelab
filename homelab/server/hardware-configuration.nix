{ config, lib, pkgs, modulesPath, ... }:

{
  imports =
    [ (modulesPath + "/installer/scan/not-detected.nix")
    ];

  boot.initrd.availableKernelModules = [ "vmd" "xhci_pci" "ahci" "nvme" "usbhid" "sd_mod" ];
  boot.initrd.kernelModules = [ "dm-snapshot" ];
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];

  boot.kernelParams = [ 
    "i915.enable_guc=2" 
  ];

  fileSystems."/" =
    { device = "/dev/disk/by-uuid/e2b2f094-a55e-42e1-8196-3b2987b94eee";
      fsType = "ext4";
    };

  fileSystems."/boot" =
    { device = "/dev/disk/by-uuid/00A9-C6A0";
      fsType = "vfat";
      options = [ "fmask=0077" "dmask=0077" ];
    };

  swapDevices =
    [ { device = "/dev/disk/by-uuid/a2172f3a-782c-448a-8991-78add1dad62b"; }
    ];

  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.br-4374dc3991f8.useDHCP = lib.mkDefault true;
  # networking.interfaces.br-5328aa218b25.useDHCP = lib.mkDefault true;
  # networking.interfaces.br-b67c479d4f82.useDHCP = lib.mkDefault true;
  # networking.interfaces.br-e2f7862a1dd2.useDHCP = lib.mkDefault true;
  # networking.interfaces.docker0.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp4s0.useDHCP = lib.mkDefault true;
  # networking.interfaces.veth0d58d48.useDHCP = lib.mkDefault true;
  # networking.interfaces.vethc343009.useDHCP = lib.mkDefault true;
  # networking.interfaces.wg0-mullvad.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
