{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        nut
        usbutils
    ];

    environment.etc."nut/passwordFile" = {
        text = ''
            admin
        '';
    };

    power.ups = {
        enable = true;

        ups."ups" = {
            driver = "usbhid-ups";
            port = "auto";
        };

        users.upsmon = {
            passwordFile = "/etc/nut/passwordFile";
        };

        upsmon.monitor."ups".user = "upsmon";
    };

    # environment.etc."nut/ups.conf" = {
    #     text = ''
    #         [ups]
    #         driver = "usbhid-ups"
    #         port = "auto"
    #         vendorid = "0463"
    #         productid = "FFFF"
    #         product = "Ellipse ECO"
    #         serial = "000000000"
    #         vendor = "EATON"
    #     '';
    # };
    # environment.etc."nut/nut.conf" = {
    #     text = ''
    #         MODE=standalone
    #     '';
    # };
    # environment.etc."nut/upsd.users" = {
    #     text = ''
    #         [admin]
    #         password = "admin"
    #         actions = SET
    #         instcmds = ALL
    #     '';
    # };
}
