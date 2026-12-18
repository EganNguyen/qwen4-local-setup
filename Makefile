SHELL := /bin/bash

.PHONY: all check install models start settings opencode pi bench verify stop

all:
	./scripts/setup-all.sh

check:
	./scripts/00-check.sh

install:
	./scripts/10-install-omlx.sh

models:
	./scripts/20-download-models.sh

start:
	./scripts/30-start-omlx.sh

settings:
	./scripts/31-apply-model-settings.sh

opencode:
	./scripts/40-configure-opencode.sh

pi:
	./scripts/41-configure-pi.sh

bench:
	python3 ./scripts/50-benchmark.py

verify:
	./scripts/60-verify.sh

stop:
	./scripts/99-stop-omlx.sh
