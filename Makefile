K ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" k
KACT ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact
KFIK ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kfik
KACT_PORT ?= 10358

.PHONY: lock build build-server build-client up down status ci run launch test e2e smoke check layers clean

lock:
	$(K) lock

build: build-server build-client

build-server:
	@mkdir -p build data
	$(K) build --locked --offline server_main.k -O2 -o build/kchat-server

build-client:
	@mkdir -p build
	$(K) build --locked --offline main.k -O2 -o build/kchat

up:
	$(KACT) up --port $(KACT_PORT)

down:
	$(KACT) down --port $(KACT_PORT)

status:
	$(KACT) get --port $(KACT_PORT)

ci:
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
	$(K) check --locked --offline ui_test.k
	$(K) check --locked --offline e2e_live.k

test: layers
	$(K) --locked --offline --debug pb_test.k
	$(K) --locked --offline --debug ui_test.k

e2e: layers build-server
	@(set -e; $(KACT) up --port $(KACT_PORT) >/tmp/kchat_kact_e2e.log 2>&1 & UP_PID=$$!; \
	  trap '$(KACT) down --port $(KACT_PORT) >/dev/null 2>&1 || true; kill $$UP_PID >/dev/null 2>&1 || true; wait $$UP_PID 2>/dev/null || true' EXIT; \
	  sleep 2; $(KACT) wait --port $(KACT_PORT) --timeout 120; \
	  KCHAT_LIVE_E2E=1 $(K) --locked --offline --debug e2e_live.k)

smoke: build-client
	./build/kchat --smoke

clean:
	rm -rf build .kact data/*.db*

.PHONY: macos-app
macos-app: build-client
	mkdir -p build/KChat.app/Contents/MacOS build/KChat.app/Contents/Resources
	cp build/kchat build/KChat.app/Contents/MacOS/
	cp assets/KChat-Flat.icns build/KChat.app/Contents/Resources/KChat.icns
	cp assets/Info.plist build/KChat.app/Contents/

.PHONY: check-models
check-models:
	bash scripts/model-check.sh
