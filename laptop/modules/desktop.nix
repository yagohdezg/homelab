{ pkgs, ... }:

{
    services.xserver.enable = true;
    services.xserver.xkb.layout = "es";
    services.displayManager.sddm.enable = true;
    services.desktopManager.plasma6.enable = true;
    environment.plasma6.excludePackages = [ pkgs.kdePackages.okular ];
}
