{
    lib,
    stdenv,
    fetchurl,
    dpkg,
    autoPatchelfHook,
    dbus,
    fontconfig,
    freetype,
    gdk-pixbuf,
    gtk3,
    harfbuzz,
    libglvnd,
    libsecret,
    libxcb,
    libxkbcommon,
    openssl,
    sqlite,
    vulkan-loader,
    wayland,
}:

stdenv.mkDerivation (finalAttrs: {
    pname = "crypt";
    version = "0.3.3";

    src = fetchurl {
        url = "https://anoma.ly/release/crypt/files/${finalAttrs.passthru.digest}/Crypt-linux-x64.deb";
        sha256 = finalAttrs.passthru.digest;
    };

    nativeBuildInputs = [
        autoPatchelfHook
        dpkg
    ];

    buildInputs = [
        dbus
        fontconfig
        freetype
        harfbuzz
        libxcb
        libxkbcommon
        openssl
        sqlite
        stdenv.cc.cc.lib
        wayland
    ];

    appendRunpaths = [
        (lib.makeLibraryPath [
            gdk-pixbuf
            gtk3
            libglvnd
            libsecret
            vulkan-loader
            wayland
        ])
    ];

    dontStrip = true;

    installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp -r usr/. $out/
        substituteInPlace $out/share/applications/ly.anoma.inbox.desktop \
            --replace-fail /usr/bin/inbox $out/bin/inbox
        runHook postInstall
    '';

    passthru.digest = "090981664759915a735a592c1a50c07fb2049a8ab06e7a8dac34c0b1dfe19c90";

    meta = {
        description = "Fast, private desktop email client";
        homepage = "https://anoma.ly/crypt";
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
        platforms = [ "x86_64-linux" ];
        mainProgram = "inbox";
    };
})
