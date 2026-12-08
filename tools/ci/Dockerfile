# GitHub's ubuntu-latest, as far as zui's CI uses it. local_ci.py passes the
# packages every `apt-get install` in the workflow and its actions names.
# gcc is there because Zig asks `cc` where the system's headers are, such
# as X11's, and the runner has one, as it has Rust.
FROM ubuntu:26.04

ARG APT_PACKAGES
ARG ZIG_VERSION

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates curl git minisign python3 xz-utils xauth \
        gcc libc6-dev rustup \
        $APT_PACKAGES \
    && curl -fsSLo /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends /tmp/chrome.deb \
    && rm -rf /tmp/chrome.deb /var/lib/apt/lists/*

ENV RUSTUP_HOME=/opt/rustup
RUN rustup toolchain install stable --profile minimal && rustup default stable

RUN node_release=$(curl -fsSL https://nodejs.org/dist/latest-v22.x/SHASUMS256.txt | grep -o 'node-v[0-9.]*-linux-x64.tar.xz' | head -1) \
    && curl -fsSL "https://nodejs.org/dist/latest-v22.x/$node_release" | tar -xJ -C /opt \
    && ln -s /opt/${node_release%.tar.xz}/bin/node /usr/local/bin/node

# ziglang.org asks automated downloads to use its community mirrors, and can
# be slow enough to outlast local CI's limits. A mirror is trusted only for a
# tarball signed with Zig's key whose signature names that very file.
ARG ZIG_PUBLIC_KEY=RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U
RUN tarball="zig-x86_64-linux-$ZIG_VERSION.tar.xz" \
    && mirrors=$(curl -fsSL --max-time 30 https://ziglang.org/download/community-mirrors.txt | shuf || true) \
    && for mirror in $mirrors "https://ziglang.org/download/$ZIG_VERSION"; do \
        curl -fsSL --max-time 180 -o "/tmp/$tarball" "$mirror/$tarball?source=zui-local-ci" \
        && curl -fsSL --max-time 30 -o "/tmp/$tarball.minisig" "$mirror/$tarball.minisig?source=zui-local-ci" \
        && minisign -Vqm "/tmp/$tarball" -x "/tmp/$tarball.minisig" -P "$ZIG_PUBLIC_KEY" \
        && grep '^trusted comment:' "/tmp/$tarball.minisig" | tr '\t ' '\n\n' | grep -qxF "file:$tarball" \
        && break; \
        echo "Zig from $mirror failed its download or its signature; trying the next mirror"; \
        rm -f "/tmp/$tarball" "/tmp/$tarball.minisig"; \
    done \
    && tar -xJf "/tmp/$tarball" -C /opt \
    && rm "/tmp/$tarball" "/tmp/$tarball.minisig" \
    && ln -s /opt/zig-x86_64-linux-$ZIG_VERSION/zig /usr/local/bin/zig
