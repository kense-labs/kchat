import { bytesToHex, hexToBytes } from '@noble/hashes/utils';
import { decodeCalldata } from '../core/calldata';
import {
  createMnemonic,
  decodePersonalSignParam,
  deriveFromMnemonic,
  deriveFromSinglePrivKey,
  encodeErc20Transfer,
  isValidMnemonic,
  personalSign,
  signEip1559Tx,
  signTypedDataV4,
} from '../core/keyring';
import { DEFAULT_NETWORKS, KCHAT_COINS, findNetwork } from '../core/networks';
import { computeUsdCents, fetchUsdPricesMicro, formatUnits, formatUsdCents, parseUnits } from '../core/prices';
import {
  clearRpcCache,
  fetchCustomTokenBalances,
  fetchErc20Metadata,
  fetchEvmBalances,
  fetchTronBalances,
  rpcCall,
} from '../core/rpc';
import { sendTrc20Usdt, sendTrx } from '../core/tron';
import {
  DEFAULT_SETTINGS,
  type ActivityRecord,
  type ApprovalKind,
  type ApprovalRequest,
  type AssetBalance,
  type CustomToken,
  type NetworkConfig,
  type PublicWalletState,
  type WalletAccount,
  type WalletSettings,
} from '../core/types';
import {
  decryptKcbBackup,
  decryptVaultWithPassword,
  decryptVaultWithSessionKey,
  encryptKcbBackup,
  encryptVault,
  exportSessionKeyB64,
  importSessionKeyB64,
  reencryptVaultWithSessionKey,
  zeroize,
  type EncryptedVaultBlob,
  type VaultSecretPayload,
} from '../core/vault';

const ALARM_AUTO_LOCK = 'kchat-wallet-auto-lock';
const ALARM_TX_POLL = 'kchat-wallet-tx-poll';
const STORAGE_LOCAL_KEY = 'kchat_wallet_state_v1';
const STORAGE_SESSION_KEY = 'kchat_wallet_session_key_v1';
const CHANNEL_REQ = 'KCHAT_WALLET_REQ';
const CHANNEL_RES = 'KCHAT_WALLET_RES';
const CHANNEL_EVT = 'KCHAT_WALLET_EVT';

interface PersistedState {
  vaultBlob: EncryptedVaultBlob | null;
  accounts: WalletAccount[];
  activeAccountId: string | null;
  activeChainId: string;
  networks: NetworkConfig[];
  connectedOrigins: Record<string, string[]>;
  balances: AssetBalance[];
  customTokens: CustomToken[];
  totalUsdCents: number;
  balancesUpdatedAt: number;
  activities: ActivityRecord[];
  settings: WalletSettings;
}

function emptyBalances(): AssetBalance[] {
  return KCHAT_COINS.map((c) => ({
    code: c.code,
    name: c.name,
    networkLabel: c.networkLabel,
    brandHex: c.brandHex,
    glyph: c.glyph,
    decimals: c.decimals,
    balanceRaw: '0',
    balanceFormatted: c.decimals <= 6 ? '0.00' : '0.0000',
    usdPriceMicro: c.defaultPriceMicro,
    usdCents: 0,
    usdFormatted: '$0.00',
  }));
}

function defaultPersistedState(): PersistedState {
  return {
    vaultBlob: null,
    accounts: [],
    activeAccountId: null,
    activeChainId: '0x1',
    networks: DEFAULT_NETWORKS,
    connectedOrigins: {},
    balances: emptyBalances(),
    customTokens: [],
    totalUsdCents: 0,
    balancesUpdatedAt: 0,
    activities: [],
    settings: { ...DEFAULT_SETTINGS },
  };
}

let stateCache: PersistedState | null = null;
let sessionKeyMem: CryptoKey | null = null;
let approvalWindowId: number | null = null;
let failedUnlockCount = 0;
let unlockBlockedUntil = 0;

interface PendingApproval {
  request: ApprovalRequest;
  resolve: (approved: boolean) => void;
}

const pendingApprovals = new Map<string, PendingApproval>();
const dappPorts = new Map<chrome.runtime.Port, string>(); // port -> origin

async function loadState(): Promise<PersistedState> {
  if (stateCache) return stateCache;
  const res = await chrome.storage.local.get(STORAGE_LOCAL_KEY);
  const saved = res[STORAGE_LOCAL_KEY] as Partial<PersistedState> | undefined;
  stateCache = {
    ...defaultPersistedState(),
    ...(saved ?? {}),
    settings: { ...DEFAULT_SETTINGS, ...(saved?.settings ?? {}) },
    networks: saved?.networks?.length ? saved.networks : DEFAULT_NETWORKS,
    balances: saved?.balances?.length === KCHAT_COINS.length ? saved.balances : emptyBalances(),
    customTokens: Array.isArray(saved?.customTokens) ? saved.customTokens : [],
  };
  return stateCache;
}

async function saveState(st: PersistedState): Promise<void> {
  stateCache = st;
  await chrome.storage.local.set({ [STORAGE_LOCAL_KEY]: st });
}

async function getSessionKey(): Promise<CryptoKey | null> {
  if (sessionKeyMem) return sessionKeyMem;
  try {
    const res = await chrome.storage.session.get(STORAGE_SESSION_KEY);
    const b64 = res[STORAGE_SESSION_KEY] as string | undefined;
    if (!b64) return null;
    sessionKeyMem = await importSessionKeyB64(b64);
    return sessionKeyMem;
  } catch {
    return null;
  }
}

async function setSessionKey(key: CryptoKey | null): Promise<void> {
  sessionKeyMem = key;
  if (key) {
    const b64 = await exportSessionKeyB64(key);
    await chrome.storage.session.set({ [STORAGE_SESSION_KEY]: b64 });
    await resetAutoLockAlarm();
  } else {
    await chrome.storage.session.remove(STORAGE_SESSION_KEY);
    await chrome.alarms.clear(ALARM_AUTO_LOCK);
  }
}

async function resetAutoLockAlarm(): Promise<void> {
  const st = await loadState();
  const mins = Math.max(1, st.settings.autoLockMinutes || 15);
  await chrome.alarms.create(ALARM_AUTO_LOCK, { delayInMinutes: mins });
}

async function scheduleTxPollIfNeeded(st: PersistedState): Promise<void> {
  const hasPendingEvm = st.activities.some((a) => a.status === 'pending' && a.chainId.startsWith('0x'));
  if (hasPendingEvm) {
    await chrome.alarms.create(ALARM_TX_POLL, { delayInMinutes: 0.25 });
  } else {
    await chrome.alarms.clear(ALARM_TX_POLL);
  }
}

async function getSecretPayload(): Promise<VaultSecretPayload> {
  const st = await loadState();
  if (!st.vaultBlob) throw new Error('Wallet not initialized');
  const key = await getSessionKey();
  if (!key) throw new Error('Wallet is locked');
  return decryptVaultWithSessionKey(st.vaultBlob, key);
}

async function getActiveAccount(st: PersistedState): Promise<WalletAccount | null> {
  if (!st.accounts.length) return null;
  return st.accounts.find((a) => a.id === st.activeAccountId) ?? st.accounts[0];
}

async function withActivePrivKey<T>(
  kind: 'evm' | 'tron',
  fn: (privKey: Uint8Array, account: WalletAccount) => Promise<T> | T,
): Promise<T> {
  const st = await loadState();
  const acct = await getActiveAccount(st);
  if (!acct) throw new Error('No active account');
  const secrets = await getSecretPayload();
  let priv: Uint8Array | null = null;
  try {
    if (acct.source === 'hd') {
      const m = secrets.mnemonics[0];
      if (!m) throw new Error('Missing HD mnemonic');
      const derived = deriveFromMnemonic(m.phrase, acct.hdIndex ?? 0);
      if (kind === 'tron') {
        priv = derived.tronPrivKey;
        zeroize(derived.evmPrivKey);
      } else {
        priv = derived.evmPrivKey;
        zeroize(derived.tronPrivKey);
      }
    } else {
      const imp = secrets.importedKeys.find((k) => k.id === acct.id);
      if (!imp) throw new Error('Missing imported private key');
      priv = hexToBytes(imp.privKeyHex.replace(/^0x/i, ''));
    }
    return await fn(priv, acct);
  } finally {
    zeroize(priv);
  }
}

function broadcastEvent(event: string, data: unknown, targetOrigin?: string): void {
  for (const [port, origin] of dappPorts.entries()) {
    if (targetOrigin && origin !== targetOrigin) continue;
    try {
      port.postMessage({ channel: CHANNEL_EVT, event, data });
    } catch {
      dappPorts.delete(port);
    }
  }
}

async function buildPublicState(): Promise<PublicWalletState> {
  const st = await loadState();
  const key = await getSessionKey();
  return {
    initialized: Boolean(st.vaultBlob),
    unlocked: Boolean(st.vaultBlob && key),
    activeAccountId: st.activeAccountId,
    accounts: st.accounts,
    activeChainId: st.activeChainId,
    networks: st.networks,
    connectedOrigins: st.connectedOrigins,
    balances: st.balances,
    customTokens: st.customTokens.filter((t) => t.chainId.toLowerCase() === st.activeChainId.toLowerCase()),
    totalUsdCents: st.totalUsdCents,
    totalUsdFormatted: formatUsdCents(st.totalUsdCents),
    balancesUpdatedAt: st.balancesUpdatedAt,
    activities: st.activities.slice(0, 50),
    settings: st.settings,
    pendingApprovalCount: pendingApprovals.size,
  };
}

async function refreshBalances(force = false): Promise<PublicWalletState> {
  const st = await loadState();
  const acct = await getActiveAccount(st);
  if (!acct) return buildPublicState();
  if (force) clearRpcCache();
  const net = findNetwork(st.networks, st.activeChainId);
  const chainTokens = st.customTokens.filter((t) => t.chainId.toLowerCase() === net.chainId.toLowerCase());

  const [evm, tron, prices, customRawList] = await Promise.all([
    fetchEvmBalances(net, acct.evmAddress, force).catch(() => ({ nativeRaw: 0n, usdtRaw: 0n, usdcRaw: 0n })),
    fetchTronBalances(acct.tronAddress, st.settings.tronApiKey).catch(() => ({ trxRaw: 0n, usdtTrc20Raw: 0n })),
    fetchUsdPricesMicro(force),
    fetchCustomTokenBalances(
      net,
      acct.evmAddress,
      chainTokens.map((t) => t.address),
      force,
    ).catch(() => chainTokens.map(() => 0n)),
  ]);

  for (let i = 0; i < chainTokens.length; i++) {
    const raw = customRawList[i] ?? 0n;
    chainTokens[i].balanceRaw = raw.toString();
    chainTokens[i].balanceFormatted = formatUnits(raw, chainTokens[i].decimals, 4);
  }

  const rawByCode: Record<AssetBalance['code'], bigint> = {
    USDT: evm.usdtRaw + tron.usdtTrc20Raw,
    USDC: evm.usdcRaw,
    TRX: tron.trxRaw,
    ETH: evm.nativeRaw,
    BTC: 0n,
    SOL: 0n,
  };

  let totalCents = 0;
  st.balances = KCHAT_COINS.map((coin) => {
    const raw = rawByCode[coin.code];
    const priceMicro = prices[coin.code];
    const cents = computeUsdCents(raw, coin.decimals, priceMicro);
    totalCents += cents;
    return {
      code: coin.code,
      name: coin.name,
      networkLabel: coin.code === 'ETH' ? net.name : coin.networkLabel,
      brandHex: coin.brandHex,
      glyph: coin.glyph,
      decimals: coin.decimals,
      balanceRaw: raw.toString(),
      balanceFormatted: formatUnits(raw, coin.decimals, coin.decimals <= 6 ? 2 : 4),
      usdPriceMicro: priceMicro,
      usdCents: cents,
      usdFormatted: formatUsdCents(cents),
    };
  });
  st.totalUsdCents = totalCents;
  st.balancesUpdatedAt = Date.now();
  await saveState(st);
  return buildPublicState();
}

async function pollPendingTransactions(): Promise<void> {
  const st = await loadState();
  let changed = false;
  for (const act of st.activities) {
    if (act.status !== 'pending' || !act.chainId.startsWith('0x')) continue;
    const net = findNetwork(st.networks, act.chainId);
    try {
      const receipt = (await rpcCall(net, 'eth_getTransactionReceipt', [act.hash], true)) as {
        status?: string;
      } | null;
      if (receipt && typeof receipt.status === 'string') {
        act.status = receipt.status === '0x1' ? 'confirmed' : 'failed';
        changed = true;
      }
    } catch {
      // retry next alarm
    }
  }
  if (changed) {
    await saveState(st);
    await refreshBalances(true).catch(() => {});
  }
  await scheduleTxPollIfNeeded(st);
}

async function openApprovalWindow(): Promise<void> {
  if (approvalWindowId !== null) {
    try {
      await chrome.windows.update(approvalWindowId, { focused: true });
      return;
    } catch {
      approvalWindowId = null;
    }
  }
  const win = await chrome.windows.create({
    url: chrome.runtime.getURL('approval.html'),
    type: 'popup',
    width: 400,
    height: 620,
    focused: true,
  });
  approvalWindowId = win.id ?? null;
}

function requestApproval(
  kind: ApprovalKind,
  origin: string,
  chainId: string,
  account: string,
  payload: Record<string, unknown>,
  meta?: { title?: string; favicon?: string },
): Promise<boolean> {
  const id = crypto.randomUUID();
  const request: ApprovalRequest = {
    id,
    kind,
    origin,
    title: meta?.title,
    favicon: meta?.favicon,
    chainId,
    account,
    payload,
    createdAt: Date.now(),
  };
  return new Promise<boolean>((resolve) => {
    pendingApprovals.set(id, { request, resolve });
    openApprovalWindow().catch(() => {
      pendingApprovals.delete(id);
      resolve(false);
    });
  });
}

chrome.windows.onRemoved.addListener((winId) => {
  if (winId === approvalWindowId) {
    approvalWindowId = null;
    for (const [id, entry] of pendingApprovals.entries()) {
      pendingApprovals.delete(id);
      entry.resolve(false);
    }
  }
});

chrome.alarms.onAlarm.addListener(async (alarm) => {
  if (alarm.name === ALARM_AUTO_LOCK) {
    await setSessionKey(null);
    broadcastEvent('accountsChanged', []);
  } else if (alarm.name === ALARM_TX_POLL) {
    await pollPendingTransactions();
  }
});

// ---- Send EVM Transaction Helper ----

async function sendEvmTx(params: {
  to: string;
  valueWei: bigint;
  data?: string;
  gasLimit?: bigint;
  gasTier?: 'slow' | 'normal' | 'fast';
  overrideNonce?: bigint;
  overrideMaxFee?: bigint;
  overridePriorityFee?: bigint;
  assetLabel: string;
  amountFormatted: string;
}): Promise<string> {
  const st = await loadState();
  const net = findNetwork(st.networks, st.activeChainId);

  return withActivePrivKey('evm', async (privKey, acct) => {
    const [nonceHex, gasPriceHex, priorityHex] = (await Promise.all([
      params.overrideNonce !== undefined
        ? Promise.resolve('0x' + params.overrideNonce.toString(16))
        : rpcCall(net, 'eth_getTransactionCount', [acct.evmAddress, 'pending'], true),
      rpcCall(net, 'eth_gasPrice', [], true).catch(() => '0x3b9aca00'),
      rpcCall(net, 'eth_maxPriorityFeePerGas', [], true).catch(() => '0x3b9aca00'),
    ])) as [string, string, string];

    const nonce = params.overrideNonce ?? BigInt(nonceHex || '0x0');
    const baseFee = BigInt(gasPriceHex || '0x3b9aca00');
    const rawPriority = BigInt(priorityHex || '0x3b9aca00');
    const mult = params.gasTier === 'fast' ? 130n : params.gasTier === 'slow' ? 90n : 110n;
    const maxPriorityFeePerGas =
      params.overridePriorityFee ?? ((rawPriority * mult) / 100n || 1_000_000_000n);
    const maxFeePerGas = params.overrideMaxFee ?? (baseFee * 2n * mult) / 100n + maxPriorityFeePerGas;

    let gasLimit = params.gasLimit ?? 0n;
    if (gasLimit <= 0n) {
      try {
        const est = (await rpcCall(
          net,
          'eth_estimateGas',
          [
            {
              from: acct.evmAddress,
              to: params.to,
              value: '0x' + params.valueWei.toString(16),
              data: params.data || '0x',
            },
          ],
          true,
        )) as string;
        gasLimit = (BigInt(est) * 120n) / 100n;
      } catch {
        gasLimit = params.data && params.data !== '0x' ? 90_000n : 21_000n;
      }
    }

    const { rawTx, txHash } = signEip1559Tx(privKey, {
      chainId: net.chainIdNum,
      nonce,
      maxPriorityFeePerGas,
      maxFeePerGas,
      gasLimit,
      to: params.to,
      value: params.valueWei,
      data: params.data,
    });

    const broadcastHash = (await rpcCall(net, 'eth_sendRawTransaction', [rawTx], true)) as string;
    const finalHash = broadcastHash || txHash;

    st.activities.unshift({
      id: crypto.randomUUID(),
      hash: finalHash,
      chainId: net.chainId,
      from: acct.evmAddress,
      to: params.to,
      asset: params.assetLabel,
      amountFormatted: params.amountFormatted,
      status: 'pending',
      createdAt: Date.now(),
      nonce: Number(nonce),
      explorerUrl: net.explorerUrl ? `${net.explorerUrl}/tx/${finalHash}` : undefined,
      maxFeePerGas: maxFeePerGas.toString(),
      maxPriorityFeePerGas: maxPriorityFeePerGas.toString(),
      gasLimit: gasLimit.toString(),
      valueWei: params.valueWei.toString(),
      data: params.data || '0x',
    });
    if (st.activities.length > 100) st.activities.length = 100;
    await saveState(st);
    await scheduleTxPollIfNeeded(st);
    return finalHash;
  });
}

// ---- EIP-1193 dApp Request Router ----

const READ_PASSTHROUGH = new Set([
  'eth_blockNumber',
  'eth_getBalance',
  'eth_call',
  'eth_estimateGas',
  'eth_gasPrice',
  'eth_maxPriorityFeePerGas',
  'eth_feeHistory',
  'eth_getTransactionCount',
  'eth_getTransactionReceipt',
  'eth_getTransactionByHash',
  'eth_getCode',
  'eth_getStorageAt',
  'eth_getLogs',
  'eth_getBlockByNumber',
  'eth_getBlockByHash',
]);

async function handleDappRpc(
  origin: string,
  method: string,
  params: unknown[],
  meta: { title?: string; favicon?: string },
): Promise<unknown> {
  const st = await loadState();
  const net = findNetwork(st.networks, st.activeChainId);

  if (method === 'eth_chainId') return net.chainId;
  if (method === 'net_version') return String(net.chainIdNum);

  if (method === 'eth_accounts') {
    const key = await getSessionKey();
    if (!key) return [];
    return st.connectedOrigins[origin] ?? [];
  }

  if (method === 'wallet_revokePermissions') {
    delete st.connectedOrigins[origin];
    await saveState(st);
    broadcastEvent('accountsChanged', [], origin);
    return null;
  }

  if (method === 'eth_requestAccounts') {
    const acct = await getActiveAccount(st);
    if (!acct) throw Object.assign(new Error('KChat Wallet is not initialized'), { code: 4100 });
    const key = await getSessionKey();
    if (key && st.connectedOrigins[origin]?.length) {
      return st.connectedOrigins[origin];
    }
    const approved = await requestApproval('connect', origin, net.chainId, acct.evmAddress, {}, meta);
    if (!approved) throw Object.assign(new Error('User rejected the request'), { code: 4001 });
    const latest = await loadState();
    const active = await getActiveAccount(latest);
    if (!active) throw Object.assign(new Error('No active account'), { code: 4100 });
    latest.connectedOrigins[origin] = [active.evmAddress];
    await saveState(latest);
    broadcastEvent('accountsChanged', [active.evmAddress], origin);
    return [active.evmAddress];
  }

  if (method === 'personal_sign') {
    const connected = st.connectedOrigins[origin];
    const acct = await getActiveAccount(st);
    if (!connected?.length || !acct) {
      throw Object.assign(new Error('Site is not connected to KChat Wallet'), { code: 4100 });
    }
    const rawParam = String(params[0] ?? '');
    const msgBytes = decodePersonalSignParam(rawParam);
    const decodedText = new TextDecoder('utf-8', { fatal: false }).decode(msgBytes);
    const approved = await requestApproval(
      'personal_sign',
      origin,
      net.chainId,
      acct.evmAddress,
      { raw: rawParam, message: decodedText },
      meta,
    );
    if (!approved) throw Object.assign(new Error('User rejected signing'), { code: 4001 });
    await resetAutoLockAlarm();
    return withActivePrivKey('evm', (priv) => personalSign(priv, msgBytes));
  }

  if (method === 'eth_signTypedData_v4' || method === 'eth_signTypedData') {
    const connected = st.connectedOrigins[origin];
    const acct = await getActiveAccount(st);
    if (!connected?.length || !acct) {
      throw Object.assign(new Error('Site is not connected to KChat Wallet'), { code: 4100 });
    }
    const typedDataRaw = typeof params[1] === 'string' ? params[1] : JSON.stringify(params[1] ?? params[0] ?? {});
    const approved = await requestApproval(
      'sign_typed_data',
      origin,
      net.chainId,
      acct.evmAddress,
      { typedData: typedDataRaw },
      meta,
    );
    if (!approved) throw Object.assign(new Error('User rejected typed data signing'), { code: 4001 });
    await resetAutoLockAlarm();
    return withActivePrivKey('evm', (priv) => signTypedDataV4(priv, typedDataRaw));
  }

  if (method === 'eth_sendTransaction') {
    const connected = st.connectedOrigins[origin];
    const acct = await getActiveAccount(st);
    if (!connected?.length || !acct) {
      throw Object.assign(new Error('Site is not connected to KChat Wallet'), { code: 4100 });
    }
    const txObj = (params[0] ?? {}) as Record<string, string>;
    const valueWei = txObj.value ? BigInt(txObj.value) : 0n;
    const decoded = decodeCalldata(txObj.data);
    const approved = await requestApproval(
      'send_tx',
      origin,
      net.chainId,
      acct.evmAddress,
      {
        to: txObj.to ?? '',
        valueWei: valueWei.toString(),
        valueEth: formatUnits(valueWei, 18, 6),
        data: txObj.data ?? '0x',
        symbol: net.symbol,
        decoded,
      },
      meta,
    );
    if (!approved) throw Object.assign(new Error('User rejected transaction'), { code: 4001 });
    await resetAutoLockAlarm();
    return sendEvmTx({
      to: txObj.to ?? '',
      valueWei,
      data: txObj.data,
      gasLimit: txObj.gas ? BigInt(txObj.gas) : undefined,
      assetLabel: net.symbol,
      amountFormatted: formatUnits(valueWei, 18, 6),
    });
  }

  if (method === 'wallet_switchEthereumChain') {
    const targetChainId = String((params[0] as { chainId?: string } | undefined)?.chainId ?? '').toLowerCase();
    const found = st.networks.find((n) => n.chainId.toLowerCase() === targetChainId);
    if (!found) {
      throw Object.assign(new Error(`Unrecognized chain ID ${targetChainId}`), { code: 4902 });
    }
    st.activeChainId = found.chainId;
    await saveState(st);
    broadcastEvent('chainChanged', found.chainId);
    return null;
  }

  if (method === 'wallet_addEthereumChain') {
    const cfg = params[0] as {
      chainId?: string;
      chainName?: string;
      rpcUrls?: string[];
      nativeCurrency?: { symbol?: string; decimals?: number };
      blockExplorerUrls?: string[];
    };
    if (!cfg?.chainId || !cfg?.chainName || !cfg?.rpcUrls?.length) {
      throw Object.assign(new Error('Invalid chain parameters'), { code: -32602 });
    }
    const existing = st.networks.find((n) => n.chainId.toLowerCase() === cfg.chainId!.toLowerCase());
    if (!existing) {
      st.networks.push({
        chainId: cfg.chainId,
        chainIdNum: parseInt(cfg.chainId, 16),
        name: cfg.chainName,
        symbol: cfg.nativeCurrency?.symbol || 'ETH',
        decimals: cfg.nativeCurrency?.decimals || 18,
        rpcUrls: cfg.rpcUrls,
        explorerUrl: cfg.blockExplorerUrls?.[0] || '',
      });
    }
    st.activeChainId = cfg.chainId;
    await saveState(st);
    broadcastEvent('chainChanged', cfg.chainId);
    return null;
  }

  if (READ_PASSTHROUGH.has(method)) {
    return rpcCall(net, method, params);
  }

  throw Object.assign(new Error(`Unsupported method: ${method}`), { code: 4200 });
}

chrome.runtime.onConnect.addListener((port) => {
  if (port.name !== 'kchat-dapp-bridge') return;
  const senderUrl = port.sender?.url || '';
  let origin = 'unknown';
  try {
    origin = new URL(senderUrl).origin;
  } catch {
    origin = 'unknown';
  }
  dappPorts.set(port, origin);

  port.onDisconnect.addListener(() => {
    dappPorts.delete(port);
  });

  port.onMessage.addListener(async (msg: Record<string, unknown>) => {
    if (msg.channel !== CHANNEL_REQ || typeof msg.id !== 'number' || typeof msg.method !== 'string') return;
    const params = Array.isArray(msg.params) ? msg.params : [];
    try {
      const result = await handleDappRpc(origin, msg.method, params, {
        title: typeof msg.pageTitle === 'string' ? msg.pageTitle : undefined,
        favicon: typeof msg.favicon === 'string' ? msg.favicon : undefined,
      });
      port.postMessage({ channel: CHANNEL_RES, id: msg.id, result });
    } catch (err) {
      const e = err as Error & { code?: number };
      port.postMessage({
        channel: CHANNEL_RES,
        id: msg.id,
        error: { code: e.code ?? -32603, message: e.message || 'Internal error' },
      });
    }
  });
});

// ---- Extension UI Message Router ----

async function handleUiMessage(msg: { type: string; payload?: Record<string, unknown> }): Promise<unknown> {
  const p = msg.payload ?? {};

  switch (msg.type) {
    case 'wallet_getState':
      return buildPublicState();

    case 'wallet_generateMnemonic':
      return { mnemonic: createMnemonic(128) };

    case 'wallet_createHd': {
      const password = String(p.password ?? '');
      if (password.length < 8) throw new Error('Password must be at least 8 characters');
      const phrase = String(p.mnemonic ?? '').trim() || createMnemonic(128);
      if (!isValidMnemonic(phrase)) throw new Error('Invalid BIP-39 recovery phrase');

      const derived = deriveFromMnemonic(phrase, 0);
      zeroize(derived.evmPrivKey);
      zeroize(derived.tronPrivKey);

      const acct: WalletAccount = {
        id: crypto.randomUUID(),
        name: 'Account 1',
        source: 'hd',
        hdIndex: 0,
        evmAddress: derived.evmAddress,
        tronAddress: derived.tronAddress,
        btcAddress: derived.btcAddress,
        solAddress: derived.solAddress,
        createdAt: Date.now(),
      };
      const secrets: VaultSecretPayload = {
        mnemonics: [{ id: crypto.randomUUID(), phrase, nextIndex: 1 }],
        importedKeys: [],
      };
      const { blob, sessionKey } = await encryptVault(secrets, password);
      const st = await loadState();
      st.vaultBlob = blob;
      st.accounts = [acct];
      st.activeAccountId = acct.id;
      await saveState(st);
      await setSessionKey(sessionKey);
      return refreshBalances(true);
    }

    case 'wallet_importPrivateKey': {
      const privKeyHex = String(p.privateKey ?? '').trim().replace(/^0x/i, '');
      const name = String(p.name ?? '').trim() || 'Imported Account';
      const password = String(p.password ?? '');
      const derived = deriveFromSinglePrivKey(privKeyHex);
      const st = await loadState();
      const acct: WalletAccount = {
        id: crypto.randomUUID(),
        name,
        source: 'privateKey',
        evmAddress: derived.evmAddress,
        tronAddress: derived.tronAddress,
        btcAddress: derived.btcAddress,
        createdAt: Date.now(),
      };

      if (!st.vaultBlob) {
        if (password.length < 8) throw new Error('Password must be at least 8 characters');
        const secrets: VaultSecretPayload = {
          mnemonics: [],
          importedKeys: [{ id: acct.id, name, source: 'privateKey', privKeyHex }],
        };
        const { blob, sessionKey } = await encryptVault(secrets, password);
        st.vaultBlob = blob;
        st.accounts = [acct];
        st.activeAccountId = acct.id;
        await saveState(st);
        await setSessionKey(sessionKey);
      } else {
        const key = await getSessionKey();
        if (!key) throw new Error('Unlock wallet first to import an additional key');
        const secrets = await decryptVaultWithSessionKey(st.vaultBlob, key);
        secrets.importedKeys.push({ id: acct.id, name, source: 'privateKey', privKeyHex });
        st.vaultBlob = await reencryptVaultWithSessionKey(st.vaultBlob, secrets, key);
        st.accounts.push(acct);
        st.activeAccountId = acct.id;
        await saveState(st);
      }
      return refreshBalances(true);
    }

    case 'wallet_importKcb': {
      const bytesArr = p.bytes as number[] | undefined;
      const kcbPassword = String(p.kcbPassword ?? '');
      const walletPassword = String(p.walletPassword ?? kcbPassword);
      if (!Array.isArray(bytesArr) || bytesArr.length !== 148) {
        throw new Error('Invalid KChat .kcb file (expected 148 bytes)');
      }
      const { privKeyHex, scopeHex } = decryptKcbBackup(new Uint8Array(bytesArr), kcbPassword);
      const derived = deriveFromSinglePrivKey(privKeyHex);
      const st = await loadState();
      const acct: WalletAccount = {
        id: crypto.randomUUID(),
        name: 'KChat Wallet',
        source: 'kcb',
        evmAddress: derived.evmAddress,
        tronAddress: derived.tronAddress,
        btcAddress: derived.btcAddress,
        createdAt: Date.now(),
      };

      if (!st.vaultBlob) {
        if (walletPassword.length < 8) throw new Error('Wallet password must be at least 8 characters');
        const secrets: VaultSecretPayload = {
          mnemonics: [],
          importedKeys: [{ id: acct.id, name: acct.name, source: 'kcb', privKeyHex, kcbScopeHex: scopeHex }],
        };
        const { blob, sessionKey } = await encryptVault(secrets, walletPassword);
        st.vaultBlob = blob;
        st.accounts = [acct];
        st.activeAccountId = acct.id;
        await saveState(st);
        await setSessionKey(sessionKey);
      } else {
        const key = await getSessionKey();
        if (!key) throw new Error('Unlock wallet first');
        const secrets = await decryptVaultWithSessionKey(st.vaultBlob, key);
        secrets.importedKeys.push({ id: acct.id, name: acct.name, source: 'kcb', privKeyHex, kcbScopeHex: scopeHex });
        st.vaultBlob = await reencryptVaultWithSessionKey(st.vaultBlob, secrets, key);
        st.accounts.push(acct);
        st.activeAccountId = acct.id;
        await saveState(st);
      }
      return refreshBalances(true);
    }

    case 'wallet_exportKcb': {
      const password = String(p.password ?? '');
      if (password.length < 6) throw new Error('Backup password must be at least 6 characters');
      const st = await loadState();
      const serverUrl = String(p.serverUrl ?? st.settings.kchatServerUrl);
      const orgId = String(p.orgId ?? '100001');
      return withActivePrivKey('evm', (priv, acct) => {
        const bytes = encryptKcbBackup(bytesToHex(priv), password, serverUrl, orgId, 'desktop');
        return { bytes: Array.from(bytes), filename: `kchat-wallet-${acct.evmAddress.slice(2, 8)}.kcb` };
      });
    }

    case 'wallet_unlock': {
      const now = Date.now();
      if (now < unlockBlockedUntil) {
        const waitSec = Math.ceil((unlockBlockedUntil - now) / 1000);
        throw new Error(`Too many failed attempts. Try again in ${waitSec}s`);
      }
      const password = String(p.password ?? '');
      const st = await loadState();
      if (!st.vaultBlob) throw new Error('Wallet not initialized');
      try {
        const { sessionKey } = await decryptVaultWithPassword(st.vaultBlob, password);
        failedUnlockCount = 0;
        unlockBlockedUntil = 0;
        await setSessionKey(sessionKey);
        const acct = await getActiveAccount(st);
        if (acct) {
          for (const [origin, addrs] of Object.entries(st.connectedOrigins)) {
            if (addrs.length) broadcastEvent('accountsChanged', addrs, origin);
          }
        }
        return refreshBalances(false);
      } catch (err) {
        failedUnlockCount += 1;
        if (failedUnlockCount >= 5) {
          unlockBlockedUntil = Date.now() + 30_000;
          failedUnlockCount = 0;
        }
        throw err;
      }
    }

    case 'wallet_lock': {
      await setSessionKey(null);
      broadcastEvent('accountsChanged', []);
      return buildPublicState();
    }

    case 'wallet_resetWallet': {
      await setSessionKey(null);
      await chrome.alarms.clear(ALARM_TX_POLL);
      stateCache = defaultPersistedState();
      await chrome.storage.local.remove(STORAGE_LOCAL_KEY);
      broadcastEvent('accountsChanged', []);
      return buildPublicState();
    }

    case 'wallet_addHdAccount': {
      const st = await loadState();
      const key = await getSessionKey();
      if (!st.vaultBlob || !key) throw new Error('Wallet is locked');
      const secrets = await decryptVaultWithSessionKey(st.vaultBlob, key);
      const m = secrets.mnemonics[0];
      if (!m) throw new Error('No HD mnemonic in this wallet');
      const idx = m.nextIndex;
      const derived = deriveFromMnemonic(m.phrase, idx);
      zeroize(derived.evmPrivKey);
      zeroize(derived.tronPrivKey);
      m.nextIndex += 1;
      const acct: WalletAccount = {
        id: crypto.randomUUID(),
        name: `Account ${idx + 1}`,
        source: 'hd',
        hdIndex: idx,
        evmAddress: derived.evmAddress,
        tronAddress: derived.tronAddress,
        btcAddress: derived.btcAddress,
        solAddress: derived.solAddress,
        createdAt: Date.now(),
      };
      st.vaultBlob = await reencryptVaultWithSessionKey(st.vaultBlob, secrets, key);
      st.accounts.push(acct);
      st.activeAccountId = acct.id;
      await saveState(st);
      return refreshBalances(true);
    }

    case 'wallet_renameAccount': {
      const accountId = String(p.accountId ?? '');
      const name = String(p.name ?? '').trim().slice(0, 32);
      if (!name) throw new Error('Account name cannot be empty');
      const st = await loadState();
      const found = st.accounts.find((a) => a.id === accountId);
      if (!found) throw new Error('Account not found');
      found.name = name;
      await saveState(st);
      return buildPublicState();
    }

    case 'wallet_selectAccount': {
      const accountId = String(p.accountId ?? '');
      const st = await loadState();
      const found = st.accounts.find((a) => a.id === accountId);
      if (!found) throw new Error('Account not found');
      st.activeAccountId = found.id;
      for (const origin of Object.keys(st.connectedOrigins)) {
        st.connectedOrigins[origin] = [found.evmAddress];
        broadcastEvent('accountsChanged', [found.evmAddress], origin);
      }
      await saveState(st);
      return refreshBalances(true);
    }

    case 'wallet_selectNetwork': {
      const chainId = String(p.chainId ?? '');
      const st = await loadState();
      const found = st.networks.find((n) => n.chainId.toLowerCase() === chainId.toLowerCase());
      if (!found) throw new Error('Network not found');
      st.activeChainId = found.chainId;
      await saveState(st);
      broadcastEvent('chainChanged', found.chainId);
      return refreshBalances(true);
    }

    case 'wallet_addCustomNetwork': {
      const name = String(p.name ?? '').trim();
      const rpcUrl = String(p.rpcUrl ?? '').trim();
      const symbol = String(p.symbol ?? 'ETH').trim().toUpperCase();
      const explorerUrl = String(p.explorerUrl ?? '').trim();
      if (!name || !rpcUrl.startsWith('http')) throw new Error('Invalid network name or RPC URL');
      const probe: NetworkConfig = {
        chainId: '0x0',
        chainIdNum: 0,
        name,
        symbol,
        decimals: 18,
        rpcUrls: [rpcUrl],
        explorerUrl,
      };
      const chainIdHex = String(await rpcCall(probe, 'eth_chainId', [], true)).toLowerCase();
      if (!/^0x[0-9a-f]+$/.test(chainIdHex)) throw new Error('RPC did not return a valid eth_chainId');
      probe.chainId = chainIdHex;
      probe.chainIdNum = parseInt(chainIdHex, 16);
      const st = await loadState();
      const idx = st.networks.findIndex((n) => n.chainId.toLowerCase() === chainIdHex);
      if (idx >= 0) st.networks[idx] = probe;
      else st.networks.push(probe);
      st.activeChainId = chainIdHex;
      await saveState(st);
      broadcastEvent('chainChanged', chainIdHex);
      return refreshBalances(true);
    }

    case 'wallet_addCustomToken': {
      const address = String(p.address ?? '').trim();
      if (!/^0x[0-9a-fA-F]{40}$/.test(address)) throw new Error('Invalid ERC-20 contract address');
      const st = await loadState();
      const net = findNetwork(st.networks, st.activeChainId);
      const meta = await fetchErc20Metadata(net, address);
      const exists = st.customTokens.some(
        (t) => t.chainId.toLowerCase() === net.chainId.toLowerCase() && t.address.toLowerCase() === address.toLowerCase(),
      );
      if (!exists) {
        st.customTokens.push({
          chainId: net.chainId,
          address,
          symbol: meta.symbol,
          decimals: meta.decimals,
        });
        await saveState(st);
      }
      return refreshBalances(true);
    }

    case 'wallet_removeCustomToken': {
      const address = String(p.address ?? '').toLowerCase();
      const st = await loadState();
      st.customTokens = st.customTokens.filter(
        (t) => !(t.chainId.toLowerCase() === st.activeChainId.toLowerCase() && t.address.toLowerCase() === address),
      );
      await saveState(st);
      return buildPublicState();
    }

    case 'wallet_refreshBalances':
      await resetAutoLockAlarm();
      await pollPendingTransactions();
      return refreshBalances(true);

    case 'wallet_sendAsset': {
      const asset = String(p.asset ?? 'ETH');
      const to = String(p.to ?? '').trim();
      const amount = String(p.amount ?? '').trim();
      const gasTier = (p.gasTier as 'slow' | 'normal' | 'fast') || 'normal';
      const st = await loadState();
      const net = findNetwork(st.networks, st.activeChainId);

      if (asset === 'TRX' || asset === 'USDT_TRC20') {
        const hash = await withActivePrivKey('tron', async (privKey, acct) => {
          const minor = parseUnits(amount, 6);
          const txId =
            asset === 'TRX'
              ? await sendTrx({
                  privKey,
                  fromTronAddress: acct.tronAddress,
                  toTronAddress: to,
                  amountSun: minor,
                  apiKey: st.settings.tronApiKey,
                })
              : await sendTrc20Usdt({
                  privKey,
                  fromTronAddress: acct.tronAddress,
                  toTronAddress: to,
                  amountMinor: minor,
                  apiKey: st.settings.tronApiKey,
                });
          st.activities.unshift({
            id: crypto.randomUUID(),
            hash: txId,
            chainId: 'tron:mainnet',
            from: acct.tronAddress,
            to,
            asset: asset === 'TRX' ? 'TRX' : 'USDT (TRC-20)',
            amountFormatted: amount,
            status: 'confirmed',
            createdAt: Date.now(),
            explorerUrl: `https://tronscan.org/#/transaction/${txId}`,
          });
          await saveState(st);
          return txId;
        });
        await resetAutoLockAlarm();
        return { hash, state: await buildPublicState() };
      }

      if (!/^0x[0-9a-fA-F]{40}$/.test(to)) throw new Error('Invalid recipient 0x address');

      let hash: string;
      if (asset === 'ETH') {
        const valueWei = parseUnits(amount, 18);
        hash = await sendEvmTx({
          to,
          valueWei,
          gasTier,
          assetLabel: net.symbol,
          amountFormatted: amount,
        });
      } else if (asset === 'USDT' || asset === 'USDC') {
        const contract = asset === 'USDT' ? net.usdtContract : net.usdcContract;
        if (!contract) throw new Error(`${asset} contract not configured on ${net.name}`);
        const minor = parseUnits(amount, 6);
        const data = encodeErc20Transfer(to, minor);
        hash = await sendEvmTx({
          to: contract,
          valueWei: 0n,
          data,
          gasTier,
          assetLabel: asset,
          amountFormatted: amount,
        });
      } else {
        const custom = st.customTokens.find(
          (t) => t.chainId.toLowerCase() === net.chainId.toLowerCase() && t.address.toLowerCase() === asset.toLowerCase(),
        );
        if (!custom) throw new Error(`Unsupported asset: ${asset}`);
        const minor = parseUnits(amount, custom.decimals);
        hash = await sendEvmTx({
          to: custom.address,
          valueWei: 0n,
          data: encodeErc20Transfer(to, minor),
          gasTier,
          assetLabel: custom.symbol,
          amountFormatted: amount,
        });
      }
      await resetAutoLockAlarm();
      return { hash, state: await buildPublicState() };
    }

    case 'wallet_speedUpTx': {
      const id = String(p.id ?? '');
      const st = await loadState();
      const orig = st.activities.find((a) => a.id === id);
      if (!orig || orig.status !== 'pending' || orig.nonce === undefined) {
        throw new Error('Transaction cannot be sped up');
      }
      const prevMax = BigInt(orig.maxFeePerGas || '20000000000');
      const prevPrio = BigInt(orig.maxPriorityFeePerGas || '2000000000');
      const hash = await sendEvmTx({
        to: orig.to,
        valueWei: BigInt(orig.valueWei || '0'),
        data: orig.data,
        gasLimit: orig.gasLimit ? BigInt(orig.gasLimit) : undefined,
        overrideNonce: BigInt(orig.nonce),
        overrideMaxFee: (prevMax * 125n) / 100n + 1_000_000_000n,
        overridePriorityFee: (prevPrio * 125n) / 100n + 500_000_000n,
        assetLabel: `${orig.asset} (加速)`,
        amountFormatted: orig.amountFormatted,
      });
      return { hash, state: await buildPublicState() };
    }

    case 'wallet_cancelTx': {
      const id = String(p.id ?? '');
      const st = await loadState();
      const orig = st.activities.find((a) => a.id === id);
      if (!orig || orig.status !== 'pending' || orig.nonce === undefined) {
        throw new Error('Transaction cannot be cancelled');
      }
      const prevMax = BigInt(orig.maxFeePerGas || '20000000000');
      const prevPrio = BigInt(orig.maxPriorityFeePerGas || '2000000000');
      const hash = await sendEvmTx({
        to: orig.from,
        valueWei: 0n,
        data: '0x',
        gasLimit: 21_000n,
        overrideNonce: BigInt(orig.nonce),
        overrideMaxFee: (prevMax * 125n) / 100n + 1_000_000_000n,
        overridePriorityFee: (prevPrio * 125n) / 100n + 500_000_000n,
        assetLabel: 'Cancel Tx',
        amountFormatted: '0',
      });
      return { hash, state: await buildPublicState() };
    }

    case 'wallet_disconnectOrigin': {
      const origin = String(p.origin ?? '');
      const st = await loadState();
      delete st.connectedOrigins[origin];
      await saveState(st);
      broadcastEvent('accountsChanged', [], origin);
      return buildPublicState();
    }

    case 'wallet_updateSettings': {
      const st = await loadState();
      st.settings = { ...st.settings, ...(p as Partial<WalletSettings>) };
      await saveState(st);
      await resetAutoLockAlarm();
      return buildPublicState();
    }

    case 'wallet_revealMnemonic': {
      const password = String(p.password ?? '');
      const st = await loadState();
      if (!st.vaultBlob) throw new Error('Wallet not initialized');
      const { payload } = await decryptVaultWithPassword(st.vaultBlob, password);
      const phrase = payload.mnemonics[0]?.phrase;
      if (!phrase) throw new Error('This wallet was imported via single private key / .kcb (no mnemonic)');
      return { mnemonic: phrase };
    }

    case 'wallet_getPendingApprovals':
      return {
        approvals: Array.from(pendingApprovals.values()).map((x) => x.request),
        unlocked: Boolean(await getSessionKey()),
        theme: (await loadState()).settings.theme,
      };

    case 'wallet_resolveApproval': {
      const id = String(p.id ?? '');
      const approved = Boolean(p.approved);
      const entry = pendingApprovals.get(id);
      if (entry) {
        pendingApprovals.delete(id);
        entry.resolve(approved);
      }
      if (pendingApprovals.size === 0 && approvalWindowId !== null) {
        const wid = approvalWindowId;
        approvalWindowId = null;
        chrome.windows.remove(wid).catch(() => {});
      }
      return { remaining: pendingApprovals.size };
    }

    default:
      throw new Error(`Unknown UI message: ${msg.type}`);
  }
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (!msg || typeof msg.type !== 'string') return false;
  handleUiMessage(msg)
    .then((data) => sendResponse({ ok: true, data }))
    .catch((err: Error) => sendResponse({ ok: false, error: err?.message || String(err) }));
  return true;
});
