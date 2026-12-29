K ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" k
KACT ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact
KFIK ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kfik
KMOBILE ?= ../kmobile/build/kmobile
KACT_PORT ?= 10358

.PHONY: lock build build-server build-client up down status ci run launch test e2e smoke check layers clean dist release android-test android-apk android-release ios-sim mobile-dev

lock:
	$(K) lock

build: build-server build-client build-cli

.PHONY: build-cli install-cli
build-cli: build/cli/kchat

build/cli/kchat: cli_main.k k.kcl k.lock Makefile $(shell find src -name '*.k')
	@mkdir -p build/cli
	$(K) build --locked --offline cli_main.k -o build/cli/kchat

install-cli: build-cli
	install -d "$(HOME)/.local/bin"
	install -m 755 build/cli/kchat "$(HOME)/.local/bin/kchat"

build/wallet/ethers.js: scripts/prepare_wallet.py
	python3 -B scripts/prepare_wallet.py

build-server: build/kchat-server build/wallet/ethers.js
	@mkdir -p data

build/kchat-server: server_main.k assets/kchat-flat-128.png assets/auth-bg.png k.kcl k.lock Makefile $(shell find server src/domain -name '*.k')
	@mkdir -p build
	$(K) build --locked --offline server_main.k -O2 -o build/kchat-server

# Cold -O2 desktop builds can take longer than the kact readiness window.
# Build once before starting the supervisor, then let kact track input changes.
build-client: build/kchat

build/kchat: server/domain/eth_wallet.k scripts/ci/build-client-offline.sh main.k k.kcl k.lock Makefile $(shell find src assets -type f ! -name 'cli_*.k' ! -name '*_commands.k' ! -name 'kchat_cli.k')
	@mkdir -p build
	bash scripts/ci/build-client-offline.sh $(K)

up: build-server build-client
	$(KACT) up --port $(KACT_PORT)

down:
	$(KACT) down --port $(KACT_PORT)

status:
	$(KACT) get --port $(KACT_PORT)

ci: build-server build-client
	$(KACT) ci --port $(KACT_PORT) --timeout 120

run: build-client
	./build/kchat

launch: build-client
	./build/kchat

layers:
	python3 scripts/check_layers.py
	$(KFIK) validate --config gateway/kchat.acl

check: layers
	$(K) verify --locked --offline device_wallet_test.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/device_wallet.k --solver builtin --stats
	@set -e; for entry in cli_main.k cli_test.k cli_*_test.k radar_test.k radar_service_test.k cli_live.k async_net_test.k perf_state_test.k server_perf_test.k perf_render_test.k redis_client_test.k redis_directory_test.k; do \
	  $(K) check --locked --offline "$$entry"; done
	$(K) check --locked --offline admission_live.k
	$(K) check --locked --offline server_main.k
	$(K) check --locked --offline main.k
	$(K) check --locked --offline pb_test.k
	$(K) check --locked --offline draft_writer_test.k
	$(K) check --locked --offline session_test.k
	$(K) check --locked --offline ui_test.k
	$(K) check --locked --offline kcode_bridge_test.k
	$(K) check --locked --offline kcode_workbench_test.k
	$(K) verify --locked --offline src/domain/kcode_model.k --solver builtin --stats
	$(K) check --locked --offline update_e2e.k
	$(K) check --locked --offline e2e_live.k
	$(K) check --locked --offline session_live.k
	$(K) check --locked --offline mobile_main.k
	$(K) check --locked --offline mobile_test.k
	$(K) verify --locked --offline src/domain/unread.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/radar.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/admin_policy.k --solver builtin --stats

build/ui_test: scripts/ci/ui-test-cc.sh ui_test.k k.kcl k.lock Makefile $(shell find src server -name '*.k')
	@mkdir -p build
	$(K) build --locked --offline --debug -O2 --cc "$(CURDIR)/scripts/ci/ui-test-cc.sh" ui_test.k -o build/ui_test

test: layers build/ui_test
	$(K) build --locked --offline device_wallet_test.k -O2 -o build/device_wallet_test
	./build/device_wallet_test
	python3 -B scripts/test_e2e_ports.py
	@set -e; for entry in cli_test.k cli_*_test.k radar_test.k radar_service_test.k; do \
	  $(K) --locked --offline --debug "$$entry"; done
	# The large client-state fixtures exceed TinyCC's expression stack.
	@set -e; for name in perf_state_test server_perf_test perf_render_test; do \
	  $(K) build --locked --offline --debug "$$name.k" -o "build/$$name"; \
	  "./build/$$name"; done
	$(K) test --build --locked --offline --debug --timeout 120 async_net_test.k
	$(K) test --build --locked --offline --debug --timeout 30 draft_writer_test.k
	$(K) --locked --offline --debug pb_test.k
	@set -e; test_dir=$$(mktemp -d); trap 'rm -r "$$test_dir"' EXIT; \
	  KCHAT_TEST_DIR="$$test_dir" $(K) --locked --offline --debug session_test.k
	./build/ui_test
	$(K) build --locked --offline kcode_bridge_test.k -o build/kcode_bridge_test
	./build/kcode_bridge_test
	$(K) build --locked --offline kcode_workbench_test.k -o build/kcode_workbench_test
	./build/kcode_workbench_test
	@mkdir -p build
	$(K) build --locked --offline update_e2e.k -o build/update_e2e
	./build/update_e2e

# Build the live test clients before the final server/desktop freshness
# check. A long native build must not consume kact's readiness window.
LIVE_INPUTS := k.kcl k.lock $(shell find server src -name '*.k')
build/e2e_live build/cli_live build/session_live build/admission_live: build/%: %.k $(LIVE_INPUTS)
	@mkdir -p build
	$(K) build --locked --offline $< -O0 -o $@

e2e: layers build/e2e_live build/cli_live build/session_live build/admission_live
	$(MAKE) build
	python3 -B scripts/check_e2e_ports.py "$(KACT_PORT)"
	@set -e; test_dir=$$(mktemp -d build/e2e.XXXXXXXX); export KCHAT_ADMIN_INITIAL_PASSWORD=$$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))'); \
	  KCHAT_STORAGE_BACKEND=local KCHAT_DATABASE_URL=$$test_dir/kchat.db $(KACT) up --port $(KACT_PORT) --arg db_path=$$test_dir/kchat.db >build/kchat_kact_e2e.log 2>&1 & up_pid=$$!; \
	  trap 'if kill -0 $$up_pid 2>/dev/null; then $(KACT) down --port $(KACT_PORT) >/dev/null 2>&1 || kill $$up_pid; fi; wait $$up_pid || true; rm -r "$$test_dir"' EXIT; \
	  sleep 2; kill -0 $$up_pid; $(KACT) wait --port $(KACT_PORT) --timeout 600; \
	  test -s "$$test_dir/kchat.db"; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_LIVE_E2E=1 ./build/e2e_live; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_TEST_DIR="$$test_dir" ./build/cli_live; \
	  wait_for_api() { i=0; while [ $$i -lt 90 ]; do if curl --max-time 2 -fsS http://127.0.0.1:9001/health >/dev/null 2>&1; then return 0; fi; i=$$((i + 1)); sleep 1; done; echo 'kchat e2e: API did not drain after Radar sync' >&2; return 1; }; \
	  wait_for_api; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_TEST_DIR="$$test_dir" ./build/session_live; \
	  KCHAT_ADMIN_TEST_DB=isolated python3 -B scripts/test_admin_console.py

.PHONY: test-redis
test-redis:
	bash scripts/test-redis.sh

smoke: build-client
	./build/kchat --smoke

clean:
	rm -rf build dist .kact/build.db* data/*.db*

.PHONY: macos-app
macos-app: build-client
	mkdir -p build/KChat.app/Contents/MacOS build/KChat.app/Contents/Resources
	cp build/kchat build/KChat.app/Contents/MacOS/
	cp assets/KChat.icns build/KChat.app/Contents/Resources/KChat.icns
	cp assets/Info.plist build/KChat.app/Contents/

.PHONY: check-models check-smt
check-smt:
	python3 scripts/check_session_guards.py

check-models: check-smt
	bash scripts/model-check.sh

dist:
	bash scripts/ci/release.sh

release:
	bash scripts/ci/release.sh --publish --android

android-test: layers
	$(K) check --locked --offline mobile_main.k
	$(K) check --locked --offline mobile_test.k
	@mkdir -p build
	$(K) build --locked --offline mobile_test.k -o build/mobile_test
	./build/mobile_test
	$(K) verify --locked --offline src/domain/mobile_nav.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/activity.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/mobile_motion.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/ios_iloader.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/emoji_catalog.k --solver builtin --stats
	$(K) verify --locked --offline src/interfaces/mobile_aurora.k --solver builtin --stats
	$(K) verify --locked --offline update_e2e.k --solver builtin --stats

android-apk:
	$(KMOBILE) build --dir . --target android-apk

android-release:
	bash scripts/ci/build-android.sh

ios-sim:
	$(KMOBILE) build --dir . --target ios-sim

ios-iloader:
	bash scripts/ci/build-ios-iloader.sh

ios-test: android-test ios-iloader

mobile-dev:
	$(KMOBILE) dev --dir .
