FROM node:24-bookworm-slim
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates unzip libfontconfig1 libx11-6 libxext6 libxcursor1 libxinerama1 libxi6 libxrandr2 libgl1 libasound2 && rm -rf /var/lib/apt/lists/*
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
ARG QQ_GODOT_VERSION=4.6.2-stable
COPY --from=qq-runtime --chmod=755 godot ./server/ranking/vendor/godot
RUN server/ranking/vendor/godot --headless --version | grep -F "${QQ_GODOT_VERSION%-stable}.stable.official."
COPY server ./server
COPY build/web ./build/web
COPY deploy/contabo/bundle.mjs ./deploy/contabo/bundle.mjs
ARG QQ_RELEASE_COMMIT
RUN node deploy/contabo/bundle.mjs "$QQ_RELEASE_COMMIT"
LABEL org.opencontainers.image.revision=$QQ_RELEASE_COMMIT
ENV NODE_ENV=production PORT=3000
USER node
EXPOSE 3000
CMD ["node", "server/server.js"]
