{ ... }:

{
    config.homelab = {
        dns = "example.com";
        acmeEmail = "admin@example.com";
        adminEmail = "admin@example.com";

        openssh = {
            authorizedKeys = [
                "ssh-ed25519 AAAA... user@host"
            ];
        };

        hosts = {
            mac-mini = {
                ip = "192.0.2.10";
                hostName = "mac-mini";
            };
            camera = {
                ip = "192.0.2.20";
            };
        };

        wireguard = {
            subnet = "10.100.0.0/24";
            macMiniIp = "10.100.0.1/24";
            macMiniAddress = "10.100.0.1";
            serverAddress = "10.100.0.5";
            peers = [
                { address = "10.100.0.5"; publicKey = "REPLACE_WITH_WIREGUARD_PUBLIC_KEY"; }
            ];
        };

        prowlarrIndexers = [ ];
    };
}
