K ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" k
KACT ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact
KFIK ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kfik
KACT_PORT ?= 10358

.PHONY: lock build build-server build-client up down status ci run launch test e2e smoke check layers clean dist release

lock:
	$(K) lock

build: build-server build-client

build-server:
	@mkdir -p build data
	$(K) build --locked --offline server_main.k -O2 -o build/kchat-server

# Cold -O2 desktop builds can take longer than the kact readiness window.
# Build once before starting the supervisor, then let kact track input changes.
build-client: build/kchat

build/kchat: main.k k.kcl k.lock Makefile $(shell find src assets -type f)
	@mkdir -p build
	$(K) build --locked --offline main.k -O2 -o build/kchat

up: build-client
	$(KACT) up --port $(KACT_PORT)

down:
	$(KACT) down --port $(KACT_PORT)

status:
	$(KACT) get --port $(KACT_PORT)

ci: build-client
	$(KACT) ci --port $(KACT_PORT) --timeout 120

run: build-client
	./build/kchat

launch: build-client
	./build/kchat

layers:
	python3 scripts/check_layers.py
	$(KFIK) validate --config gateway/kchat.acl

check: layers
	$(K) check --locked --offline server_main.k
	$(K) check --locked --offline main.k
	$(K) check --locked --offline pb_test.k
	$(K) check --locked --offline session_test.k
	$(K) check --locked --offline ui_test.k
	$(K) check --locked --offline update_e2e.k
	$(K) check --locked --offline e2e_live.k
	$(K) check --locked --offline session_live.k

test: layers
	$(K) --locked --offline --debug pb_test.k
	@set -e; test_dir=$$(mktemp -d); trap 'rm -r "$$test_dir"' EXIT; \
	  KCHAT_TEST_DIR="$$test_dir" $(K) --locked --offline --debug session_test.k
	$(K) --locked --offline --debug ui_test.k
	@mkdir -p build
	$(K) build --locked --offline update_e2e.k -o build/update_e2e
	./build/update_e2e

e2e: layers build
	@set -e; test_dir=$$(mktemp -d build/e2e.XXXXXXXX); \
	  $(KACT) up --port $(KACT_PORT) --arg db_path=$$test_dir/kchat.db >build/kchat_kact_e2e.log 2>&1 & up_pid=$$!; \
	  trap 'if kill -0 $$up_pid 2>/dev/null; then $(KACT) down --port $(KACT_PORT) >/dev/null 2>&1 || kill $$up_pid; fi; wait $$up_pid || true; rm -r "$$test_dir"' EXIT; \
	  sleep 2; kill -0 $$up_pid; $(KACT) wait --port $(KACT_PORT) --timeout 120; \
	  test -s "$$test_dir/kchat.db"; \
	  KCHAT_LIVE_E2E=1 $(K) --locked --offline --debug e2e_live.k; \
	  KCHAT_TEST_DIR="$$test_dir" $(K) --locked --offline --debug session_live.k

smoke: build-client
	./build/kchat --smoke

clean:
	rm -rf build dist .kact/build.db* data/*.db*

.PHONY: macos-app
macos-app: build-client
	mkdir -p build/KChat.app/Contents/MacOS build/KChat.app/Contents/Resources
	cp build/kchat build/KChat.app/Contents/MacOS/
	cp assets/KChat-Flat.icns build/KChat.app/Contents/Resources/KChat.icns
	cp assets/Info.plist build/KChat.app/Contents/

.PHONY: check-models check-smt
check-smt:
	python3 scripts/check_session_guards.py

check-models: check-smt
	bash scripts/model-check.sh

dist:
	bash scripts/ci/release.sh

release:
	bash scripts/ci/release.sh --publish
