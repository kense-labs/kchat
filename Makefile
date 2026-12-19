CARGO ?= PATH="/opt/homebrew/opt/rustup/bin:$$HOME/.cargo/bin:/opt/homebrew/bin:$$PATH" RUSTUP_TOOLCHAIN=1.100.0 cargo

.PHONY: build run release launch test e2e smoke clippy clean

build:
	$(CARGO) build

release:
	$(CARGO) build --release

run:
	$(CARGO) run

launch: release
	./target/release/kchat

test:
	$(CARGO) test --no-default-features --features test-support

e2e:
	@(cd ../im-server && kact up --port 10350 >/tmp/kchat_im_e2e.log 2>&1 & UP_PID=$$!; \
	  trap 'cd ../im-server && kact down --port 10350 >/dev/null 2>&1 || true; wait $$UP_PID 2>/dev/null || true' EXIT; \
	  sleep 2; kact wait --port 10350 --timeout 60; \
	  cd ../kchat && KCHAT_LIVE_E2E=1 $(CARGO) test --no-default-features --features test-support -- --nocapture)

smoke:
	$(CARGO) run --no-default-features --features test-support -- --smoke

clippy:
	$(CARGO) clippy -- -D warnings
	$(CARGO) clippy --no-default-features --features test-support -- -D warnings

clean:
	$(CARGO) clean
