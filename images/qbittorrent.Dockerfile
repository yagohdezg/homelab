FROM docker.io/qbittorrentofficial/qbittorrent-nox:latest

USER root
RUN apk add --no-cache curl jq unzip
RUN curl https://api.github.com/repos/VueTorrent/VueTorrent/releases/latest \
    | jq ".assets[0].browser_download_url" \
    | xargs wget && \
    unzip vuetorrent.zip &&\
    rm vuetorrent.zip
