export PATH := $(PATH):$(HOME)/.local/bin:/opt/homebrew/bin
K_BIN ?= $(if $(wildcard ../klang/build/k),$(abspath ../klang/build/k),k)
K ?= $(K_BIN)
export K_BIN
export K_OFFLINE := 1
ifeq ($(shell uname -s),Darwin)
# Match the x86_64 packaging target so Apple Silicon builds do not inherit the
# builder's macOS version and then fail to launch on earlier 13.3+ systems.
export MACOSX_DEPLOYMENT_TARGET ?= 13.3
endif
KACT ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact
KFIK ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kfik
KMOBILE ?= ../kmobile/build/kmobile
KACT_PORT ?= 10358

.PHONY: lock build build-server build-client dev dev-demo debug up down status ci run launch test e2e smoke check layers clean dist release android-test android-apk android-release ios-sim mobile-dev

lock:
	$(K) lock

build: build-server build-client build-cli

.PHONY: stage-kasr test-dictation test-desktop-dictation test-windows-sqlite-binding
stage-kasr:
	bash scripts/ci/stage-kasr.sh build/kasr

test-windows-sqlite-binding:
	python3 -B scripts/ci/test-windows-sqlite-binding.py

KASR_PUBLIC_WAV ?= $(abspath ../kchat-asr-lab/build/audio/public.wav)
test-desktop-dictation: stage-kasr
	KASR_PUBLIC_WAV="$(KASR_PUBLIC_WAV)" K_BIN="$(K)" python3 -B tests/interfaces/desktop_dictation.py

test-dictation: stage-kasr
	$(K) build --locked --offline dictation_test.k -o build/dictation_test
	KASR_PUBLIC_WAV="$(KASR_PUBLIC_WAV)" ./build/dictation_test

.PHONY: build-cli install-cli
build-cli: build/cli/kchat
	bash scripts/ci/stage-kasr.sh build/cli/kasr

build/cli/kchat: cli_main.k k.kcl k.lock Makefile $(shell find src -name '*.k')
	@mkdir -p build/cli
	$(K) build --locked --offline cli_main.k -o build/cli/kchat

install-cli: build-cli
	bash scripts/ci/stage-kasr.sh "$(HOME)/.local/share/kchat/kasr"
	install -d "$(HOME)/.local/bin"
	install -m 755 build/cli/kchat "$(HOME)/.local/bin/kchat"

build/wallet/ethers.js: scripts/prepare_wallet.py
	python3 -B scripts/prepare_wallet.py

build-server: build/kchat-server build/wallet/ethers.js
	@mkdir -p data

build/kchat-server: server_main.k assets/kchat-flat-128.png assets/auth-bg.png web/index.html web/manifest.json web/sw.js web/app.css web/wallet-crypto.js web/app.js k.kcl k.lock Makefile $(shell find server src/domain -name '*.k')
	@mkdir -p build
	$(K) build --locked --offline server_main.k -O2 -o build/kchat-server

# Cold -O2 desktop builds can take longer than the kact readiness window.
# Build once before starting the supervisor, then let kact track input changes.
build-client: build/kchat stage-kasr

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
	@set -e; for entry in cli_main.k cli_test.k cli_*_test.k cli_live.k async_net_test.k perf_state_test.k server_perf_test.k perf_render_test.k redis_client_test.k redis_directory_test.k; do \
	  $(K) check --locked --offline "$$entry"; done
	$(K) check --locked --offline admission_live.k
	$(K) check --locked --offline server_main.k
	$(K) check --locked --offline main.k
	$(K) check --locked --offline pb_test.k
	$(K) check --locked --offline draft_writer_test.k
	$(K) check --locked --offline session_test.k
	$(K) check --locked --offline qr_login_test.k
	$(K) check --locked --offline qr_codec_test.k
	$(K) check --locked --offline wallet_login_test.k
	$(K) check --locked --offline pay_test.k
	$(K) check --locked --offline storage_test.k
	$(K) check --locked --offline outbox_test.k
	$(K) check --locked --offline plugin_test.k
	$(K) check --locked --offline plugin_live.k
	$(K) check --locked --offline push_test.k
	$(K) check --locked --offline push_live.k
	$(K) check --locked --offline observability_test.k
	$(K) check --locked --offline soak_live.k
	$(K) check --locked --offline soak_test.k
	$(K) check --locked --offline lan_live.k
	$(K) check --locked --offline ui_test.k
	$(K) check --locked --offline update_e2e.k
	$(K) check --locked --offline e2e_live.k
	$(K) check --locked --offline session_live.k
	$(K) check --locked --offline dictation_test.k
	$(K) check --locked --offline mobile_main.k
	$(K) check --locked --offline mobile_test.k
	$(K) check --locked --offline mobile_alert_test.k
	$(K) verify --locked --offline src/domain/unread.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/qr_login_payload.k --solver builtin --stats
	$(K) verify --locked --offline qr_codec_test.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/qr_login.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/wallet_login.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/admin_policy.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/crypto_pay.k --solver builtin --stats
	$(K) verify --locked --offline server/domain/crypto_pay.k --solver builtin --stats

build/ui_test: scripts/ci/build-client-offline.sh scripts/ci/ui-test-cc.sh ui_test.k k.kcl k.lock Makefile $(shell find src server tests/application tests/interfaces -name '*.k')
	@mkdir -p build
	bash scripts/ci/build-client-offline.sh --ui-test "$(K)"

test: layers build/ui_test
	$(K) build --locked --offline --debug storage_test.k -o build/storage_test
	./build/storage_test
	$(K) build --locked --offline --debug outbox_test.k -o build/outbox_test
	./build/outbox_test
	$(K) build --locked --offline --debug plugin_test.k -o build/plugin_test
	./build/plugin_test
	$(K) build --locked --offline --debug push_test.k -o build/push_test
	./build/push_test
	$(K) build --locked --offline --debug soak_test.k -o build/soak_test
	./build/soak_test
	python3 -B scripts/test_soak_output.py
	$(K) build --locked --offline --debug observability_test.k -o build/observability_test
	./build/observability_test
	$(K) build --locked --offline device_wallet_test.k -O2 -o build/device_wallet_test
	./build/device_wallet_test
	python3 -B scripts/test_e2e_ports.py
	python3 -B scripts/test_metal_samples.py
	@set -e; for entry in cli_test.k cli_*_test.k; do \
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
	$(K) build --locked --offline --debug qr_login_test.k -o build/qr_login_test
	@set -e; test_dir=$$(mktemp -d); trap 'rm -r "$$test_dir"' EXIT; \
	  KCHAT_TEST_DIR="$$test_dir" ./build/qr_login_test
	$(K) build --locked --offline --debug qr_codec_test.k -o build/qr_codec_test
	./build/qr_codec_test
	$(K) build --locked --offline --debug wallet_login_test.k -o build/wallet_login_test
	@set -e; test_dir=$$(mktemp -d); trap 'rm -r "$$test_dir"' EXIT; \
	  KCHAT_TEST_DIR="$$test_dir" ./build/wallet_login_test
	$(K) build --locked --offline --debug pay_test.k -o build/pay_test
	@set -e; test_dir=$$(mktemp -d); trap 'rm -r "$$test_dir"' EXIT; \
	  KCHAT_TEST_DIR="$$test_dir" ./build/pay_test
	./build/ui_test
	@mkdir -p build
	$(K) build --locked --offline update_e2e.k -o build/update_e2e
	./build/update_e2e

# Build the live test clients before the final server/desktop freshness
# check. A long native build must not consume kact's readiness window.
LIVE_INPUTS := k.kcl k.lock $(shell find server src tests/server -name '*.k')
build/lan_live: tests/application/lan.k tests/live_wallet.k
build/soak_live: tests/application/soak.k tests/live_wallet.k
build/e2e_live build/cli_live build/session_live build/admission_live build/plugin_live build/push_live build/soak_live build/lan_live build/live_qr_login: build/%: %.k $(LIVE_INPUTS)
	@mkdir -p build
	bash scripts/ci/build-client-offline.sh --target $< $@ "$(K)" -O0

e2e: layers build/e2e_live build/cli_live build/session_live build/admission_live build/live_qr_login
	$(MAKE) build
	python3 -B scripts/check_e2e_ports.py "$(KACT_PORT)"
	@set -e; test_dir=$$(mktemp -d build/e2e.XXXXXXXX); export KCHAT_ADMIN_INITIAL_PASSWORD=$$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))'); \
	  KCHAT_PAY_FAUCET=1 KCHAT_STORAGE_DIR="$(CURDIR)/$$test_dir/objects" KCHAT_STORAGE_BACKEND=local KCHAT_DATABASE_URL=$$test_dir/kchat.db $(KACT) up --port $(KACT_PORT) --arg db_path=$$test_dir/kchat.db >build/kchat_kact_e2e.log 2>&1 & up_pid=$$!; \
	  trap 'if kill -0 $$up_pid 2>/dev/null; then $(KACT) down --port $(KACT_PORT) >/dev/null 2>&1 || kill $$up_pid; fi; wait $$up_pid || true; rm -r "$$test_dir"' EXIT; \
	  sleep 2; kill -0 $$up_pid; $(KACT) wait --port $(KACT_PORT) --timeout 600; \
	  test -s "$$test_dir/kchat.db"; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_LIVE_E2E=1 ./build/e2e_live; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_TEST_DIR="$$test_dir" ./build/cli_live; \
	  wait_for_api() { i=0; while [ $$i -lt 90 ]; do if curl --max-time 2 -fsS http://127.0.0.1:9001/health >/dev/null 2>&1; then return 0; fi; i=$$((i + 1)); sleep 1; done; echo 'kchat e2e: API did not become ready' >&2; return 1; }; \
	  wait_for_api; \
	  python3 -B scripts/ci/check_web_assets.py http://127.0.0.1:9000; \
	  KCHAT_STORAGE_BACKEND=local KCHAT_TEST_DIR="$$test_dir" ./build/session_live; \
	  KCHAT_STORAGE_BACKEND=local ./build/live_qr_login; \
	  KCHAT_ADMIN_TEST_DB=isolated python3 -B scripts/test_admin_console.py

.PHONY: test-storage test-storage-upgrade test-plugins test-push test-observability check-proofs release-check android-live test-soak
SOAK_MODE ?= short
test-soak: build/soak_live build-server
	python3 -B -u scripts/test_soak.py --mode "$(SOAK_MODE)"

.PHONY: test-lan test-ios-wallet test-ios-system test-ios-update test-ios-migration test-android-alerts test-android-dictation test-metal
test-lan: build/lan_live build-server
	python3 -B -u scripts/test_lan.py

test-ios-wallet: build-server stage-kasr
	K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u tests/interfaces/ios_wallet.py

test-ios-system: build-server stage-kasr
	K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u tests/interfaces/ios_system.py

test-ios-update: build-server stage-kasr
	K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u tests/interfaces/ios_update.py

test-ios-migration: build-server stage-kasr
	K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u tests/interfaces/ios_system.py --migration

test-android-alerts: stage-kasr
	KMOBILE_BUNDLE_FILE="$(CURDIR)/build/kasr/zh.tzf" K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u scripts/test_android_alerts.py

test-android-dictation: stage-kasr
	KASR_PUBLIC_WAV="$(KASR_PUBLIC_WAV)" KMOBILE_BUNDLE_FILE="$(CURDIR)/build/kasr/zh.tzf" K_BIN="$(K)" KMOBILE_BIN="$(KMOBILE)" python3 -B -u scripts/test_android_dictation.py

test-metal:
	bash scripts/ci/build-client-offline.sh --release "$(K)"
	python3 -B scripts/test_metal_frames.py

test-observability: layers build/plugin_live build-server
	KCHAT_OBSERVABILITY_TEST_POSTGRES=1 python3 -B -u scripts/test_observability.py

android-live:
	K="$(K)" KMOBILE="$(KMOBILE)" bash scripts/android-emulator-live.sh
	K="$(K)" bash scripts/android-network-live.sh

test-push: layers build/push_live build-server
	KCHAT_PUSH_TEST_POSTGRES=1 python3 -B -u scripts/test_push_delivery.py

test-plugins: layers build/plugin_live build-server
	python3 -B -u scripts/test_plugin_dispatch.py

test-storage: layers build/e2e_live build/cli_live build/admission_live build-server build-cli
	python3 -B -u scripts/test_storage_matrix.py

test-storage-upgrade: build-server
	python3 -B -u scripts/test_storage_upgrade.py

check-proofs:
	K_BIN="$(K)" bash scripts/ci/verify-native.sh

# All live tests own the same kfik ports. Always run them sequentially.
release-check:
	$(MAKE) check
	$(MAKE) test
	$(MAKE) test-dictation
	$(MAKE) check-proofs
	$(MAKE) check-models
	$(MAKE) android-test
	$(MAKE) e2e
	$(MAKE) test-storage
	$(MAKE) test-storage-upgrade
	$(MAKE) test-plugins
	$(MAKE) test-push
	$(MAKE) test-observability
	$(MAKE) test-lan
	$(MAKE) test-soak
	KCHAT_TEST_POSTGRES=1 KCHAT_TEST_STACK=1 $(MAKE) test-redis
	python3 -B scripts/test_smoke.py

.PHONY: test-redis
test-redis:
	bash scripts/test-redis.sh

smoke: build-client
	./build/kchat --smoke

dev:
	bash scripts/dev.sh --debug --hot-reload

dev-demo:
	bash scripts/dev.sh --no-backend --demo --debug --hot-reload

debug:
	bash scripts/dev.sh --debug

clean:
	rm -rf build dist .kact/build.db* data/*.db*

.PHONY: macos-app
macos-app: build-client
	bash scripts/ci/stage-kasr.sh build/KChat.app/Contents/Resources/kasr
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
	$(K) build --locked --offline --debug mobile_alert_test.k -o build/mobile_alert_test
	./build/mobile_alert_test
	$(K) build --locked --offline --debug mobile_test.k -O0 --cc "$(CURDIR)/scripts/ci/ui-test-cc.sh" -o build/mobile_test
	./build/mobile_test
	@if [ "$$(uname -s)" = Darwin ]; then sh scripts/ci/check-mobile-qr.sh; fi
	$(K) build --locked --offline --debug mobile_main.k -O0 --cc "$(CURDIR)/scripts/ci/ui-test-cc.sh" -o build/mobile_entry
	@set -e; for screen in chat contacts settings; do ./build/mobile_entry --kact-probe --screen "$$screen"; done
	$(K) verify --locked --offline src/domain/mobile_nav.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/mobile_motion.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/ios_iloader.k --solver builtin --stats
	$(K) verify --locked --offline src/domain/emoji_catalog.k --solver builtin --stats
	$(K) verify --locked --offline src/interfaces/mobile_aurora.k --solver builtin --stats
	$(K) verify --locked --offline update_e2e.k --solver builtin --stats

android-apk: stage-kasr
	KMOBILE_BUNDLE_FILE="$(CURDIR)/build/kasr/zh.tzf" $(KMOBILE) build --dir . --target android-apk

android-release:
	bash scripts/ci/build-android.sh

ios-sim: stage-kasr
	KMOBILE_BUNDLE_FILE="$(CURDIR)/build/kasr/zh.tzf" $(KMOBILE) build --dir . --target ios-sim

ios-iloader:
	bash scripts/ci/build-ios-iloader.sh

ios-test: android-test ios-iloader

mobile-dev: stage-kasr
	KMOBILE_BUNDLE_FILE="$(CURDIR)/build/kasr/zh.tzf" $(KMOBILE) dev --dir .

.PHONY: test-browser-behavior
test-browser-behavior: build
	bash scripts/ci/browser-behavior.sh

.PHONY: test-voice-behavior
test-voice-behavior: build/ui_test
	bash scripts/ci/voice-behavior.sh
