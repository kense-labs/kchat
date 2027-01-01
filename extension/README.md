# KChat Wallet Browser Extension (MV3)

Self-custody multi-chain Web3 browser extension for Chrome, Edge, Brave, and Firefox (Manifest V3), designed in KChat's minimalist style with bidirectional encrypted `.kcb` backup interoperability with KChat Desktop & Android.

## Features

- **EIP-1193 & EIP-6963 (`io.kense.kchat.wallet`)**: Standard dApp provider with clean coexistence alongside MetaMask/Rabby and one-click sign-in on KChat Web Console (`/kchat/v1/auth/wallet/connect`).
- **KChat `.kcb` Bidirectional Interop**: Import & export exact 148-byte `KCB1 + KCW1` (`PBKDF2-HMAC-SHA256 600,000 rounds` + `ChaCha20-Poly1305`) backups compatible with KChat Desktop/Android.
- **Multi-Chain Support**: BIP-39 12/24-word HD wallet deriving EVM (`0x...`), TRON (`T...`), BTC (`bc1q...`), and SOL addresses, with native EVM & TRON (TRX / TRC-20 USDT) sending, Multicall3 batch balance queries, and 60s USD valuation.
- **Security & UX**: `AES-256-GCM` local vault, `chrome.storage.session` ephemeral key, auto-lock timer, 5-attempt unlock throttle, offline SVG QR codes, ERC-20 `approve` unlimited-allowance warnings, and pending tx polling with speed-up/cancel.

## Build & Package

```bash
cd extension
npm install
npm run typecheck
npm test
npm run package
```

Artifacts are emitted to `dist/`:
- `dist/chrome/` & `dist/kchat-wallet-chrome-v*.zip` (Chrome / Edge / Brave)
- `dist/firefox/` & `dist/kchat-wallet-firefox-v*.xpi` (Firefox)
- `dist/SHA256SUMS.txt`

## Local Installation

- **Chrome / Edge / Brave**: Open `chrome://extensions/`, enable **Developer mode**, click **Load unpacked**, and select `extension/dist/chrome`.
- **Firefox**: Open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on**, and select `extension/dist/firefox/manifest.json`.

## Privacy

See [PRIVACY.md](./PRIVACY.md).
