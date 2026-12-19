K ?= PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" k

.PHONY: lock build run launch test e2e smoke check clean

lock:
	$(K) lock

build:
	@mkdir -p build
	$(K) build main.k -o build/kchat

run: build
	./build/kchat

launch: build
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
	$(K) check pb_test.k
	$(K) check ui_test.k
	$(K) check e2e_live.k

test:
	$(K) --debug pb_test.k
	$(K) --debug ui_test.k

E2E_KACT_PORT ?= 10358

e2e:
	@(cd ../im-server && PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact up --port $(E2E_KACT_PORT) >/tmp/kchat_im_e2e.log 2>&1 & UP_PID=$$!; \
	  trap 'cd ../im-server && PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact down --port $(E2E_KACT_PORT) >/dev/null 2>&1 || true; kill $$UP_PID >/dev/null 2>&1 || true; wait $$UP_PID 2>/dev/null || true' EXIT; \
	  sleep 2; PATH="$$HOME/.local/bin:/opt/homebrew/bin:$$PATH" kact wait --port $(E2E_KACT_PORT) --timeout 60; \
	  cd ../kchat && KCHAT_LIVE_E2E=1 $(K) --debug e2e_live.k)

smoke: build
	./build/kchat --smoke

clean:
	rm -rf build
