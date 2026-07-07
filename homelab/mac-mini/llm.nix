{ config, lib, pkgs, ... }:

let
    # Qwen 2.5 3B Instruct — Q4_K_M quant (~2.2 GB)
    modelFile = pkgs.fetchurl {
        name = "Qwen2.5-3B-Instruct-Q4_K_M.gguf";
        url = "https://huggingface.co/bartowski/Qwen2.5-3B-Instruct-GGUF/resolve/main/Qwen2.5-3B-Instruct-Q4_K_M.gguf";
        hash = "sha256-nJ9Wo5Gjq71bidAkW/YQYIG8wxcxGdQikjXdnSMlP5Q=";
    };
in
{
    networking.firewall.allowedTCPPorts = [ 8090 ];

    systemd.services.llama-server = {
        description = "llama.cpp server — Qwen 2.5 3B Q4_K_M";
        after = [ "network.target" ];
        wantedBy = [ "multi-user.target" ];

        serviceConfig = {
            # Single-model execution mapping your JSON fields directly to CLI flags.
            ExecStart = "${pkgs.llama-cpp}/bin/llama-server --model ${modelFile} --alias qwen --host 0.0.0.0 --port 8090 --ctx-size 4096 --batch-size 512 --threads 4 --n-gpu-layers 99";

            Restart = "on-failure";
            RestartSec = 10;

            # Security hardening
            DynamicUser = true;
            StateDirectory = "llama-server";
            WorkingDirectory = "/var/lib/llama-server";
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            NoNewPrivileges = true;
            ReadWritePaths = "/var/lib/llama-server";

            # Memory: cap at 6GB to leave ~2GB for OS/services
            MemoryMax = "6G";
            MemoryHigh = "5G";
        };
    };
}