{ config, lib, pkgs, ... }:

# One non-login service user per trust domain, each with its own rootless
# podman and a non-overlapping subid range (see config.homelab.stacks).
let
    cfg = config.homelab;

    mkUser = _: stack: lib.nameValuePair stack.user {
        isSystemUser = true;
        uid = stack.uid;
        group = stack.user;
        home = "/var/lib/${stack.user}";
        createHome = true;
        # The rootless user manager must exist at boot, otherwise the quadlet
        # units of this user are never started.
        linger = true;
        subUidRanges = [ { startUid = stack.subidStart; count = 65536; } ];
        subGidRanges = [ { startGid = stack.subidStart; count = 65536; } ];
    };
in {
    users.groups = lib.mapAttrs' (_: stack: lib.nameValuePair stack.user { }) cfg.stacks;
    users.users = lib.mapAttrs' mkUser cfg.stacks;

    assertions = [
        {
            assertion =
                let
                    starts = lib.mapAttrsToList (_: s: s.subidStart) cfg.stacks;
                in
                lib.length starts == lib.length (lib.unique starts);
            message = "config.homelab.stacks: subid ranges must not overlap.";
        }
    ];
}
