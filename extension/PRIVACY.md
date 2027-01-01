# KChat Wallet Browser Extension — Privacy Policy

**Effective Date**: January 1, 2027

KChat Wallet is a non-custodial, self-hosted browser extension. Your keys and recovery phrases never leave your device.

## Data We Do NOT Collect
- We do **not** collect, transmit, store, or sell your private keys, BIP-39 recovery phrases, passwords, or `.kcb` backup files.
- We do **not** collect browsing history, analytics, advertising identifiers, or personal identity data.

## Local Storage & Permissions
- `storage`: Used exclusively to persist your locally encrypted vault (`PBKDF2-HMAC-SHA256` 600,000 rounds + `AES-256-GCM`), network/token preferences, connected site origins, and ephemeral unlock session key in `chrome.storage.session`.
- `alarms`: Used for the user-configured auto-lock timer and pending transaction receipt polling.
- `activeTab` & Content Scripts: Used to inject the standard EIP-1193 / EIP-6963 provider (`inpage.js`) and identify the requesting site origin during explicit user approval prompts.

## Network Requests
When you actively refresh balances, query prices, or broadcast signed transactions, the extension communicates directly from your browser with:
- Public or user-configured EVM JSON-RPC endpoints
- TronGrid (`api.trongrid.io`) for TRON balances and transaction broadcasting
- CoinGecko (`api.coingecko.com`) for public USD market prices

No KChat telemetry server receives your wallet secrets or signing payloads.

## Contact
For security reports or privacy inquiries, open an issue at https://github.com/kense-labs/kchat/issues.
