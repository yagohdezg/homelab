{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        nut
        usbutils
    ];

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
            passwordFile = "/etc/nixos/secrets/upsmon";
            upsmon = "primary";
        };

        # 3. Monitor Client
        # This watches the server and triggers shutdown.
        upsmon.monitor.ups = {
            user = "upsmon";
            system = "ups@localhost"; # "ups" here matches "ups.ups" above
            type = "primary";
            passwordFile = "/etc/nixos/secrets/upsmon";
        };
    };
}
