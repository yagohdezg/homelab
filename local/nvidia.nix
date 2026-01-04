{ config, pkgs, ... }:
{
    
    hardware.nvidia = {
        modesetting.enable = true;
        nvidiaPersistenced = true;
        powerManagement.enable = false;
        package = config.boot.kernelPackages.nvidiaPackages.stable;
        open = false;
    };

    hardware.graphics = {
        enable = true;
        enable32Bit = true;
    };

    environment.systemPackages = with pkgs; [
        libGL
        libGLU
        linuxPackages.nvidia_x11
        cudaPackages.cudatoolkit
        cudaPackages.cudnn
        cudaPackages.cuda_cudart
    ];
}