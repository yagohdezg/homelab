{ config, lib, ... }:

let
    postgres = lib.filterAttrs
        (_: c: lib.hasInfix "/postgres:" (toString (c.containerConfig.Image or "")))
        config.virtualisation.quadlet.containers;

    majorOf = c:
        let m = builtins.match "([0-9]+).*" (lib.last (lib.splitString ":" c.containerConfig.Image));
        in if m == null then null else lib.toInt (lib.head m);
    volumeOf = major:
        if major >= 18 then "/var/lib/postgresql" else "/var/lib/postgresql/data";

    destOf = v: let parts = lib.splitString ":" v; in
        if lib.length parts >= 2 then lib.elemAt parts 1 else "";
    binds = c: lib.filter (lib.hasPrefix "/") (c.containerConfig.Volume or [ ]);
in {
    assertions = lib.flatten (lib.mapAttrsToList (name: c:
        let major = majorOf c; in [
            {
                assertion = major != null;
                message = "${name}: cannot read the Postgres major from ${c.containerConfig.Image}; pin a numeric tag.";
            }
        ] ++ lib.optional (major != null) {
            assertion = lib.any (v: destOf v == volumeOf major) (binds c);
            message = "${name}: Postgres ${toString major} needs a host directory bound at ${volumeOf major}; otherwise the image VOLUME becomes an anonymous volume that is deleted on restart.";
        }
    ) postgres);
}
