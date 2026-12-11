FROM node:24.24.0-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8

ENV PUPPETEER_CACHE_DIR=/home/node/.cache/puppeteer
ENV XDG_CONFIG_HOME=/tmp/chromium-config \
    XDG_CACHE_HOME=/tmp/chromium-cache

WORKDIR /app

COPY --chown=node:node package.json package-lock.json* install-chrome.mjs ./

RUN PUPPETEER_SKIP_DOWNLOAD=true npm ci --omit=dev \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        curl \
        fontconfig \
        fonts-dejavu \
        fonts-liberation \
        fonts-noto-core \
        fonts-noto-color-emoji \
        unzip \
    && node install-chrome.mjs \
    && mkdir -p "$PUPPETEER_CACHE_DIR" \
    && chown -R node:node "$PUPPETEER_CACHE_DIR" \
    && npm cache clean --force \
    && rm -rf /var/lib/apt/lists/*

COPY --chown=node:node server.js server.test.js concurrency.js concurrency.test.js integrity.test.js ./

USER node

EXPOSE 3000

CMD ["node", "server.js"]
