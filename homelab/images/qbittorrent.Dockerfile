FROM docker.io/linuxserver/qbittorrent:latest

RUN curl https://api.github.com/repos/VueTorrent/VueTorrent/releases/latest \
    | jq ".assets[0].browser_download_url" \
    | xargs wget && \
    unzip vuetorrent.zip &&\
    rm vuetorrent.zip

ENTRYPOINT [ "/init" ]
