"use strict";
const { execFileSync } = require("node:child_process");
const { readFileSync, writeFileSync } = require("node:fs");
const path = require("node:path");

const mediaHost = "@mediaHost@";

const prowlarrUrl = `http://${mediaHost}:9696`;
const prowlarrKey = process.env.PROWLARR_API_KEY || "";
const torznabCachePath = path.join(__dirname, "torznab-cache.json");

const FETCH_PROWLARR_INDEXERS = `
(async () => {
    const base = process.env.PROWLARR_BASE;
    const key = process.env.PROWLARR_KEY;
    for (let attempt = 1; ; attempt++) {
        try {
            const res = await fetch(new URL("/api/v1/indexer", base), {
                headers: { "X-Api-Key": key },
                signal: AbortSignal.timeout(5000),
            });
            if (!res.ok) {
                const error = new Error("HTTP " + res.status);
                error.permanent = res.status === 401 || res.status === 403;
                throw error;
            }
            const indexers = await res.json();
            process.stdout.write(JSON.stringify(indexers
                .filter((indexer) => indexer.enable && indexer.protocol === "torrent")
                .map((indexer) => base + "/" + indexer.id + "/api?apikey=" + encodeURIComponent(key))));
            return;
        } catch (error) {
            if (error.permanent || attempt >= 5) throw error;
            await new Promise((resolve) => setTimeout(resolve, 3000));
        }
    }
})().catch((error) => {
    console.error(error.message);
    process.exit(1);
});
`;

function torznabUrlsFromProwlarr() {
    try {
        const urls = JSON.parse(
            execFileSync(process.execPath, [], {
                input: FETCH_PROWLARR_INDEXERS,
                encoding: "utf8",
                timeout: 60000,
                env: { ...process.env, PROWLARR_BASE: prowlarrUrl, PROWLARR_KEY: prowlarrKey },
            })
        );
        writeFileSync(torznabCachePath, JSON.stringify(urls));
        return urls;
    } catch (error) {
        const detail = `${error.stderr ?? error.message}`.trim().split("\n").pop();
        console.error(`[cross-seed] Prowlarr indexer lookup failed: ${detail}`);
        try {
            const cached = JSON.parse(readFileSync(torznabCachePath, "utf8"));
            console.error(`[cross-seed] falling back to ${cached.length} cached Torznab urls`);
            return cached;
        } catch {
            throw new Error("cannot read the Prowlarr indexer list and no cache exists");
        }
    }
}

const qbitUser = encodeURIComponent(process.env.QBITTORRENT_USER || "");
const qbitPass = encodeURIComponent(process.env.QBITTORRENT_PASSWORD || "");

module.exports = {
    apiKey: undefined,

    torznab: torznabUrlsFromProwlarr(),

    sonarr: [
        `http://${mediaHost}:8989/?apikey=@sonarrApiKey@`,
        `http://${mediaHost}:9898/?apikey=@sonarrAnimeApiKey@`
    ],

    radarr: [
        `http://${mediaHost}:7878/?apikey=@radarrApiKey@`
    ],

    host: "0.0.0.0",

    port: 2468,

    notificationWebhookUrls: [],

    torrentClients: [
        `qbittorrent:http://${qbitUser}:${qbitPass}@host.containers.internal:8080`
    ],

    useClientTorrents: true,

    delay: 30,

    dataDirs: [],

    linkCategory: "cross-seed-link",

    linkDirs: [
        "/downloads"
    ],

    linkType: "hardlink",

    flatLinking: false,

    matchMode: "flexible",

    skipRecheck: true,

    autoResumeMaxDownload: 52428800,

    ignoreNonRelevantFilesToResume: false,

    maxDataDepth: 2,

    torrentDir: null,

    outputDir: null,

    includeSingleEpisodes: false,

    includeNonVideos: false,

    seasonFromEpisodes: 1,

    fuzzySizeThreshold: 0.02,

    excludeOlder: "2 weeks",

    excludeRecentSearch: "3 days",

    action: "inject",

    duplicateCategories: false,

    rssCadence: "30 minutes",

    searchCadence: "1 day",

    snatchTimeout: "30 seconds",

    searchTimeout: "2 minutes",

    searchLimit: 400,

    blockList: [],
};
