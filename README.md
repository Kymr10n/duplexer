# Duplexer

<div align="center">
  <img src="logo.png" alt="Duplexer logo" width="200"/>
</div>

**Merges odd/even PDF scans into one duplex document, for scanners without a duplex unit.**

Scan the odd pages as one PDF, flip the stack, scan the even pages as another, and drop both into a
watched folder. Duplexer interleaves them in the right order and delivers the result to the
[Paperless-ngx](https://github.com/paperless-ngx/paperless-ngx) consume folder (or any folder).

```
inbox/scan1.pdf  (pages 1,3,5,7)  ─┐
                                   ├─►  consume/duplex_20241028_143022.pdf  (pages 1..8)
inbox/scan2.pdf  (pages 8,6,4,2)  ─┘
```

- Watches the inbox with inotify, and polls every minute for network mounts that do not emit events.
- Waits for files that are still being copied in before touching them.
- Never deletes anything except the pair it has merged successfully. Anything it cannot handle stays in
  the inbox and is reported once in the log.
- Keeps copies of the originals for 30 days (configurable).
- Small image (qpdf, no JVM), runs as an unprivileged user with no network.

## How pairing works

1. The inbox must contain exactly two PDFs. One file waits for its partner; three or more are refused
   until you remove the extras.
2. The older file is taken as the odd pages, unless a filename contains `odd` or `even`.
3. The odd file must have as many pages as the even file, or exactly one more. Anything else is
   refused as "not a duplex pair".
4. The even file is reversed (last scanned page first), then the two are interleaved.
   Set `EVEN_REVERSED=false` if you re-feed the even stack so it scans in forward order.

Hidden files such as macOS `._scan.pdf` resource forks are ignored.

## Quick start

### On any Docker host

```bash
docker run -d --name duplexer --restart unless-stopped \
  --user "$(id -u):$(id -g)" --network none --read-only --tmpfs /tmp --cap-drop ALL \
  -v /path/to/inbox:/duplex-inbox \
  -v /path/to/paperless/consume:/paperless-consume \
  -v /path/to/duplexer/logs:/logs \
  ghcr.io/kymr10n/duplexer:latest
```

### On a NAS via a Docker context

```bash
git clone https://github.com/Kymr10n/duplexer.git && cd duplexer
./setup.sh                  # creates .env, creates the NAS directories, validates SSH and Docker access
make build-remote up        # build the image on the NAS and start it
make logs
```

`.env` is read by the Makefile and the helper scripts only, never by the container:

| Variable | Purpose |
|----------|---------|
| `NAS_HOST` | SSH target, e.g. `admin@nas.local` |
| `DOCKER_CONTEXT` | Docker context pointing at the NAS (`docker context create nas --docker host=ssh://$NAS_HOST`) |
| `INBOX_PATH`, `CONSUME_PATH`, `LOGS_PATH` | Directories on the NAS mounted into the container |
| `USER_ID`, `GROUP_ID` | Owner of those directories; the container runs with this id |
| `IMAGE_NAME`, `CONTAINER_NAME` | Defaults `duplexer:latest` and `duplexer` |

## Configuration

Environment variables of the container, all optional. Set them under `environment:` in
[deploy/docker-compose.yml](deploy/docker-compose.yml).

| Variable | Default | Description |
|----------|---------|-------------|
| `INBOX` | `/duplex-inbox` | Watched directory |
| `OUTBOX` | `/paperless-consume` | Where merged PDFs are written |
| `LOGFILE` | `/logs/duplexer.log` | Log file (also written to the container log) |
| `BACKUP_DIR` | `/logs/backup` | Copies of the originals |
| `BACKUP_KEEP_DAYS` | `30` | Days to keep those copies; `0` disables backups |
| `EVEN_REVERSED` | `true` | Even stack was scanned last page first |
| `SETTLE_SECONDS` | `3` | Wait used to detect files that are still being written |
| `INOTIFY_TIMEOUT` | `60` | Seconds between forced inbox checks |
| `HEARTBEAT_INTERVAL` | `300` | Seconds between "still alive" log lines |
| `MAX_LOG_AGE` | `3600` | Health check fails if the log is older than this (seconds) |
| `LOG_MAX_SIZE`, `LOG_MAX_FILES` | `100 MB`, `5` | Rotation of `LOGFILE` |

## Monitoring

```bash
make logs          # follow the container log
make status        # container state
make health        # run the health check
scripts/monitor.sh # refreshing dashboard: status, inbox listing, last log lines
```

Log example:

```
[2024-10-28 14:30:22] [INFO] watcher started, monitoring /duplex-inbox (heartbeat 300s, poll 60s)
[2024-10-28 14:31:15] [INFO] one PDF in inbox, waiting for its partner: /duplex-inbox/scan1.pdf
[2024-10-28 14:31:52] [INFO] merging odd=/duplex-inbox/scan1.pdf (4 pages) even=/duplex-inbox/scan2.pdf (4 pages) -> /paperless-consume/duplex_20241028_143152.pdf
[2024-10-28 14:31:52] [INFO] done: /paperless-consume/duplex_20241028_143152.pdf (8 pages)
```

## Troubleshooting

| Symptom | Check |
|---------|-------|
| Nothing happens | `make logs`. Is the container healthy? Are both files `.pdf` and not hidden? |
| "waiting for its partner" | Only one PDF is in the inbox. Add the second scan. |
| "expected 2" | More than two PDFs. Remove the extras. |
| "not a duplex pair" | Page counts do not fit. The odd file needs the same count or one more. If the files were assigned the wrong way round, rename them `*odd*.pdf` and `*even*.pdf`. |
| "damaged or encrypted PDF" | Open the file locally; re-scan or remove it. |
| Permission denied in the log | `USER_ID`/`GROUP_ID` in `.env` must match the owner of the mounted directories. |
| Pages in the wrong order | The even stack was scanned forward: set `EVEN_REVERSED=false`. |

Manual run inside the container: `docker exec duplexer /app/merge_once.sh`.

## Development

```bash
make test           # shellcheck + test/test_merge.sh (needs shellcheck, qpdf, pdftotext, python3)
make test-docker    # the same inside a Debian container
make dev-up         # build and run against ./test-inbox, ./test-outbox, ./test-logs
python3 test/make_pdf.py test-inbox/odd.pdf  "Page 1" "Page 3"     # fixtures without a scanner
python3 test/make_pdf.py test-inbox/even.pdf "Page 4" "Page 2"
```

[docker-compose.dev.yml](docker-compose.dev.yml) also contains an optional Paperless-ngx stack that
consumes from `./test-outbox`. CI runs `make test`, builds a multi-arch image, scans it with Trivy
and publishes it to `ghcr.io/kymr10n/duplexer`.

## License

MIT, see [LICENSE](LICENSE).
