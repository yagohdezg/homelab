FROM docker.io/qbittorrentofficial/qbittorrent-nox:5.3.2-1

USER root
RUN apk add --no-cache curl jq unzip
RUN curl -fsSLo vuetorrent.zip https://github.com/VueTorrent/VueTorrent/releases/download/v2.41.0/vuetorrent.zip && \
    echo "64ddd8d8fcce502abcfe1449749725a80990fc33fafdc1faac64524b60e5ab75  vuetorrent.zip" | sha256sum -c - && \
    unzip -q vuetorrent.zip && \
    rm vuetorrent.zip
