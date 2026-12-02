{ pkgs, ... }:

let
    # The upstream package does not depend on qtwayland, so its Qt wrapper
    # does not guarantee the Wayland platform plugin is on its plugin path.
    librepods = pkgs.librepods.overrideAttrs (old: {
        buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.qt6.qtwayland ];
    });
in
{
    # LibrePods exposes the Apple-only AirPods features on Linux: per-bud and
    # case battery levels, ANC / Transparency / Adaptive modes, ear detection,
    # conversational awareness and (with DeviceID spoofing) hearing-aid tuning.
    # https://github.com/librepods-org/librepods
    environment.systemPackages = [ librepods ];

    # Identify this machine as an Apple device over Bluetooth. AirPods only
    # expose some features (notably hearing-aid settings) to Apple DeviceIDs.
    # Re-pair the AirPods after this changes if they misbehave.
    hardware.bluetooth.settings.General.DeviceID = "bluetooth:004C:0000:0000";

    # BlueZ needs a dummy AVRCP player for the stem controls (play/pause/skip)
    # to reach the media player through PipeWire/WirePlumber.
    services.pipewire.wireplumber.extraConfig."51-bluez-avrcp" = {
        "monitor.bluez.properties"."bluez5.dummy-avrcp-player" = true;
    };

    # Start the tray app with the graphical session. It has to stay running for
    # the AirPods controls and battery state to be available.
    systemd.user.services.librepods = {
        description = "LibrePods AirPods integration";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        serviceConfig = {
            ExecStart = "${librepods}/bin/librepods";
            Restart = "on-failure";
            RestartSec = 5;
        };
    };
}
