FROM debian:trixie-20261218-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    qpdf \
    inotify-tools \
    file \
    procps \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -r duplexer && useradd -r -g duplexer -s /bin/bash duplexer \
    && mkdir -p /duplex-inbox /paperless-consume /logs /app \
    && chown duplexer:duplexer /duplex-inbox /paperless-consume /logs

COPY --chmod=755 scripts/*.sh /app/

HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD /app/health_check.sh

USER duplexer
WORKDIR /app
VOLUME ["/duplex-inbox", "/paperless-consume", "/logs"]
CMD ["/app/watch.sh"]
