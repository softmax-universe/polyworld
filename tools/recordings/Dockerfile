FROM oven/bun:1.4.5
WORKDIR /app
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile --production --ignore-scripts
COPY episode.ts server.ts ./
USER bun
CMD ["bun", "server.ts"]
