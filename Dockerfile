FROM nixos/nix:latest

COPY ./rendered/* /etc/nixos/
RUN nixos-rebuild switch

