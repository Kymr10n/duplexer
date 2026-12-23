FROM debian:trixie-20261218-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    qpdf \
    inotify-tools \
    file \
    procps \
    python3 \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Match the owner of the mounted directories, see USER_ID/GROUP_ID in .env
ARG UID=1000
ARG GID=1000
RUN groupadd -g "$GID" duplexer && useradd -u "$UID" -g "$GID" -M -s /bin/bash duplexer \
    && mkdir -p /duplex-inbox /paperless-consume /logs /app \
    && chown duplexer:duplexer /duplex-inbox /paperless-consume /logs

COPY --chmod=755 scripts/ /app/

HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD /app/health_check.sh

USER duplexer
WORKDIR /app
VOLUME ["/duplex-inbox", "/paperless-consume", "/logs"]
CMD ["/app/watch.sh"]
