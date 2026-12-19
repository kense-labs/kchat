K ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" k
KACT ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact
KACT_PORT ?= 10358

.PHONY: lock build build-server build-client up down status ci run launch test e2e smoke check clean

lock:
	$(K) lock

build: build-server build-client

build-server:
	@mkdir -p build data
	$(K) build server_main.k -O2 -o build/kchat-server

build-client:
	@mkdir -p build
	$(K) build main.k -o build/kchat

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

check:
	$(K) check src/json_util.k
	$(K) check src/pb.k
	$(K) check src/api.k
	$(K) check src/ws.k
	$(K) check src/theme.k
	$(K) check src/model.k
	$(K) check src/ui.k
	$(K) check main.k
	$(K) check server/reactor.k
	$(K) check server_main.k
	$(K) check pb_test.k
	$(K) check ui_test.k
	$(K) check e2e_live.k

test:
	$(K) --debug pb_test.k
	$(K) --debug ui_test.k

e2e: build-server
	@($(KACT) up --port $(KACT_PORT) >/tmp/kchat_kact_e2e.log 2>&1 & UP_PID=$$!; \
	  trap '$(KACT) down --port $(KACT_PORT) >/dev/null 2>&1 || true; kill $$UP_PID >/dev/null 2>&1 || true; wait $$UP_PID 2>/dev/null || true' EXIT; \
	  sleep 2; $(KACT) wait --port $(KACT_PORT) --timeout 120; \
	  KCHAT_LIVE_E2E=1 $(K) --debug e2e_live.k)

smoke: build-client
	./build/kchat --smoke

clean:
	rm -rf build .kact data/*.db*
