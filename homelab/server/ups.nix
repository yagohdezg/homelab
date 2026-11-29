{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        nut
        usbutils
    ];

    sops.secrets."upsmon/password" = {};

    power.ups = {
        enable = true;
        mode = "standalone";

        ups.ups = {
            driver = "usbhid-ups";
            port = "auto"; 
            description = "Eaton Ellipse ECO";
            directives = [
                "vendorid = 0463"
                "productid = FFFF"
            ];
        };

        users.upsmon = {
            passwordFile = config.sops.secrets."upsmon/password".path;
            upsmon = "primary";
        };

        upsmon.monitor.ups = {
            user = "upsmon";
            system = "ups@localhost";
            type = "primary";
            passwordFile = config.sops.secrets."upsmon/password".path;
        };
    };
}
