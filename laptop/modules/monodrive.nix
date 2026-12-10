{ pkgs, ... }:

let
    monodrive = pkgs.stdenv.mkDerivation rec {
        pname = "monodrive";
        version = "0.1.0";

        src = pkgs.fetchurl {
            url = "https://github.com/donnes/monodrive/releases/download/v${version}/Monodrive-${version}-x86_64-linux.tar.gz";
            hash = "sha256-7pybWaxrB+u3UUq/6re3uv79+c+56/bekeigAOvgBsw=";
        };

        nativeBuildInputs = [ pkgs.autoPatchelfHook ];

        buildInputs = with pkgs; [
            stdenv.cc.cc.lib
            libxcb
            libxkbcommon
        ];

        runtimeDependencies = with pkgs; [
            libGL
            vulkan-loader
            wayland
        ];

        dontConfigure = true;
        dontBuild = true;

        installPhase = ''
            runHook preInstall
            install -Dm755 monodrive $out/bin/monodrive
            install -Dm644 monodrive.desktop $out/share/applications/monodrive.desktop
            install -Dm644 monodrive.png $out/share/icons/hicolor/512x512/apps/monodrive.png
            runHook postInstall
        '';

        meta = {
            description = "Fast file manager with whole-disk search";
            homepage = "https://monodrive.app/";
            license = pkgs.lib.licenses.mit;
            platforms = [ "x86_64-linux" ];
            mainProgram = "monodrive";
        };
    };
in
{
    environment.systemPackages = [ monodrive ];
}
