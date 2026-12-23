# Load .env if present: NAS_HOST, DOCKER_CONTEXT, NAS paths, USER_ID, GROUP_ID, image names.
ifneq (,$(wildcard ./.env))
    include .env
    export
endif

IMAGE_NAME ?= duplexer:latest
CONTAINER_NAME ?= duplexer
USER_ID ?= 1000
GROUP_ID ?= 1000
TMPDIR ?= /tmp

BUILD_ARGS = --build-arg UID=$(USER_ID) --build-arg GID=$(GROUP_ID) -t $(IMAGE_NAME) ./docker
REMOTE = docker --context $(DOCKER_CONTEXT)
COMPOSE = $(REMOTE) compose --env-file .env -f deploy/docker-compose.yml
ifneq ($(APPROVAL_EMAIL),)
    COMPOSE += -f deploy/docker-compose.approval.yml
endif
DEV_COMPOSE = docker compose -f docker-compose.dev.yml
SCRIPTS = $(wildcard docker/scripts/*.sh scripts/*.sh test/*.sh *.sh)

.PHONY: build-local build-remote up down restart logs status health \
        dev-setup dev-up dev-down dev-logs dev-shell test test-docker

# --- NAS deployment ---------------------------------------------------------
build-local:
	docker build $(BUILD_ARGS)

build-remote:
	$(REMOTE) build $(BUILD_ARGS)

up:
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

restart:
	$(COMPOSE) restart

logs:
	$(REMOTE) logs -f $(CONTAINER_NAME)

status:
	$(REMOTE) ps --filter name=$(CONTAINER_NAME)

health:
	$(REMOTE) exec $(CONTAINER_NAME) /app/health_check.sh

# --- Local development ------------------------------------------------------
dev-setup:
	./setup-dev.sh

dev-up:
	$(DEV_COMPOSE) up -d --build duplexer

dev-down:
	$(DEV_COMPOSE) down

dev-logs:
	$(DEV_COMPOSE) logs -f duplexer

dev-shell:
	$(DEV_COMPOSE) exec duplexer bash

# --- Tests ------------------------------------------------------------------
# Needs shellcheck, qpdf, pdftotext (poppler-utils) and python3.
test: export PYTHONPYCACHEPREFIX = $(TMPDIR)/duplexer-pycache
test:
	shellcheck -x -P SCRIPTDIR $(SCRIPTS)
	python3 -m py_compile docker/scripts/*.py
	python3 -m unittest discover -s test -p 'test_*.py'
	test/test_merge.sh

# Same, inside a container, for hosts without those tools.
test-docker:
	docker run --rm -v "$(CURDIR)":/work:ro -w /work debian:trixie-slim bash -c '\
	  apt-get update -qq && apt-get install -y -qq --no-install-recommends \
	    make shellcheck qpdf poppler-utils python3 file procps >/dev/null && make test'
