{ lib, llm-agents, system }:

let
    base = llm-agents.packages.${system}.t3code.override {
        providerPackages = [ ];
    };
    defaultFlag = "--set-default T3CODE_TELEMETRY_ENABLED false";
    zeroTelemetryFlags = lib.concatStringsSep " " [
        "--set T3CODE_TELEMETRY_ENABLED false"
        "--set T3CODE_OTEL_SDK_DISABLED true"
        "--set OTEL_SDK_DISABLED true"
        "--set DO_NOT_TRACK 1"
    ];
in
base.overrideAttrs (old:
    assert lib.assertMsg (lib.hasInfix defaultFlag old.installPhase)
        "t3code wrapper no longer contains expected telemetry flag";
    {
        installPhase = builtins.replaceStrings [ defaultFlag ] [ zeroTelemetryFlags ] old.installPhase;
    }
)
