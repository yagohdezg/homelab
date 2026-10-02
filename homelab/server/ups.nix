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

        # 1. Hardware Configuration
        ups.ups = {
            driver = "usbhid-ups";
            port = "auto"; 
            description = "Eaton Ellipse ECO";
            directives = [
                "vendorid = 0463"
                "productid = FFFF"
            ];
        };

        # 2. Server User
        # 'upsd' needs a user defined so the monitor can connect to it.
        users.upsmon = {
            passwordFile = config.sops.secrets."upsmon/password".path;
            upsmon = "primary";
        };

        # 3. Monitor Client
        # This watches the server and triggers shutdown.
        upsmon.monitor.ups = {
            user = "upsmon";
            system = "ups@localhost"; # "ups" here matches "ups.ups" above
            type = "primary";
            passwordFile = config.sops.secrets."upsmon/password".path;
        };
    };
}
