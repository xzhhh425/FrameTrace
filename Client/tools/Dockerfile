FROM ubuntu:24.04
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        lld nsis xz-utils dpkg file 7zip desktop-file-utils xauth xvfb libgtk-3-0t64 libasound2t64 libnss3 \
        libgbm1 libxss1 libxtst6 libatk-bridge2.0-0t64 libxkbcommon0 fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/*
