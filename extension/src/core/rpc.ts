import { MULTICALL3_ADDRESS, TRON_USDT_CONTRACT } from './networks';
import type { NetworkConfig } from './types';

interface RpcResponse {
  jsonrpc: string;
  id: number;
  result?: unknown;
  error?: { code: number; message: string; data?: unknown };
}

interface CacheEntry {
  value: unknown;
  expiresAt: number;
}

const READ_TTL_MS = 10_000;
const RPC_TIMEOUT_MS = 6_000;

const inflight = new Map<string, Promise<unknown>>();
const cache = new Map<string, CacheEntry>();

const CACHEABLE_METHODS = new Set([
  'eth_chainId',
  'eth_blockNumber',
  'eth_gasPrice',
  'eth_maxPriorityFeePerGas',
  'eth_getBalance',
  'eth_call',
]);

async function postJsonRpc(url: string, method: string, params: unknown[]): Promise<unknown> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), RPC_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error(`RPC HTTP ${res.status}`);
    const body = (await res.json()) as RpcResponse;
    if (body.error) {
      const err = new Error(body.error.message || 'RPC error') as Error & { code?: number };
      err.code = body.error.code;
      throw err;
    }
    return body.result;
  } finally {
    clearTimeout(timer);
  }
}

export async function rpcCall(
  network: NetworkConfig,
  method: string,
  params: unknown[] = [],
  bypassCache = false,
): Promise<unknown> {
  const key = `${network.chainId}:${method}:${JSON.stringify(params)}`;
  const canCache = !bypassCache && CACHEABLE_METHODS.has(method);
  if (canCache) {
    const hit = cache.get(key);
    if (hit && hit.expiresAt > Date.now()) return hit.value;
  }
  const existing = inflight.get(key);
  if (existing) return existing;

  const task = (async () => {
    let lastErr: unknown = new Error('No RPC URL configured');
    for (const url of network.rpcUrls) {
      try {
        const result = await postJsonRpc(url, method, params);
        if (canCache) {
          cache.set(key, { value: result, expiresAt: Date.now() + READ_TTL_MS });
        }
        return result;
      } catch (err) {
        lastErr = err;
      }
    }
    throw lastErr;
  })();

  inflight.set(key, task);
  try {
    return await task;
  } finally {
    inflight.delete(key);
  }
}

export function clearRpcCache(): void {
  cache.clear();
}

// Encode balanceOf(address) = 0x70a08231 + 32-byte padded address
function encodeBalanceOf(address: string): string {
  return '0x70a08231' + address.replace(/^0x/i, '').toLowerCase().padStart(64, '0');
}

// Encode Multicall3 getEthBalance(address) = 0x4d2301cc + 32-byte padded address
function encodeGetEthBalance(address: string): string {
  return '0x4d2301cc' + address.replace(/^0x/i, '').toLowerCase().padStart(64, '0');
}

function padWord(hexNoPrefix: string): string {
  return hexNoPrefix.padStart(64, '0');
}

// Encode Multicall3 aggregate3((address,bool,bytes)[]) selector 0x82ad56cb
export function encodeAggregate3(calls: Array<{ target: string; callData: string }>): string {
  const n = calls.length;
  const parts: string[] = [];
  parts.push(padWord('20')); // offset to array
  parts.push(padWord(n.toString(16))); // array length

  const encodedTuples: string[] = [];
  for (const c of calls) {
    const dataHex = c.callData.replace(/^0x/i, '');
    const dataBytesLen = dataHex.length / 2;
    const paddedData = dataHex.padEnd(Math.ceil(dataHex.length / 64) * 64, '0');
    encodedTuples.push(
      padWord(c.target.replace(/^0x/i, '').toLowerCase()) +
        padWord('1') + // allowFailure = true
        padWord('60') + // offset to bytes inside tuple
        padWord(dataBytesLen.toString(16)) +
        paddedData,
    );
  }

  let cursor = n * 32;
  for (const t of encodedTuples) {
    parts.push(padWord(cursor.toString(16)));
    cursor += t.length / 2;
  }
  parts.push(...encodedTuples);
  return '0x82ad56cb' + parts.join('');
}

export function decodeAggregate3Uint256(resultHex: string): bigint[] {
  const hex = resultHex.replace(/^0x/i, '');
  if (hex.length < 128) return [];
  const arrayOffset = parseInt(hex.slice(0, 64), 16) * 2;
  const count = parseInt(hex.slice(arrayOffset, arrayOffset + 64), 16);
  const out: bigint[] = [];
  for (let i = 0; i < count; i++) {
    const relOffPos = arrayOffset + 64 + i * 64;
    const tupleStart = arrayOffset + 64 + parseInt(hex.slice(relOffPos, relOffPos + 64), 16) * 2;
    const success = parseInt(hex.slice(tupleStart, tupleStart + 64), 16) === 1;
    const bytesRel = parseInt(hex.slice(tupleStart + 64, tupleStart + 128), 16) * 2;
    const bytesPos = tupleStart + bytesRel;
    const bytesLen = parseInt(hex.slice(bytesPos, bytesPos + 64), 16);
    if (!success || bytesLen < 32) {
      out.push(0n);
    } else {
      const valHex = hex.slice(bytesPos + 64, bytesPos + 128);
      out.push(valHex ? BigInt('0x' + valHex) : 0n);
    }
  }
  return out;
}

export interface EvmBalances {
  nativeRaw: bigint;
  usdtRaw: bigint;
  usdcRaw: bigint;
}

export async function fetchEvmBalances(
  network: NetworkConfig,
  address: string,
  bypassCache = false,
): Promise<EvmBalances> {
  const calls: Array<{ target: string; callData: string }> = [
    { target: MULTICALL3_ADDRESS, callData: encodeGetEthBalance(address) },
  ];
  const usdtIdx = network.usdtContract ? calls.length : -1;
  if (network.usdtContract) {
    calls.push({ target: network.usdtContract, callData: encodeBalanceOf(address) });
  }
  const usdcIdx = network.usdcContract ? calls.length : -1;
  if (network.usdcContract) {
    calls.push({ target: network.usdcContract, callData: encodeBalanceOf(address) });
  }

  try {
    const raw = (await rpcCall(
      network,
      'eth_call',
      [{ to: MULTICALL3_ADDRESS, data: encodeAggregate3(calls) }, 'latest'],
      bypassCache,
    )) as string;
    const decoded = decodeAggregate3Uint256(raw);
    if (decoded.length === calls.length) {
      return {
        nativeRaw: decoded[0] ?? 0n,
        usdtRaw: usdtIdx >= 0 ? (decoded[usdtIdx] ?? 0n) : 0n,
        usdcRaw: usdcIdx >= 0 ? (decoded[usdcIdx] ?? 0n) : 0n,
      };
    }
  } catch {
    // Fallback to individual calls if Multicall3 unavailable on custom RPC
  }

  const [nativeHex, usdtHex, usdcHex] = await Promise.all([
    rpcCall(network, 'eth_getBalance', [address, 'latest'], bypassCache).catch(() => '0x0'),
    network.usdtContract
      ? rpcCall(network, 'eth_call', [{ to: network.usdtContract, data: encodeBalanceOf(address) }, 'latest'], bypassCache).catch(
          () => '0x0',
        )
      : Promise.resolve('0x0'),
    network.usdcContract
      ? rpcCall(network, 'eth_call', [{ to: network.usdcContract, data: encodeBalanceOf(address) }, 'latest'], bypassCache).catch(
          () => '0x0',
        )
      : Promise.resolve('0x0'),
  ]);

  const parseHex = (h: unknown): bigint => {
    if (typeof h !== 'string' || !h.startsWith('0x') || h.length <= 2) return 0n;
    try {
      return BigInt(h);
    } catch {
      return 0n;
    }
  };

  return {
    nativeRaw: parseHex(nativeHex),
    usdtRaw: parseHex(usdtHex),
    usdcRaw: parseHex(usdcHex),
  };
}

export async function fetchTronBalances(
  tronAddress: string,
  apiKey?: string,
): Promise<{ trxRaw: bigint; usdtTrc20Raw: bigint }> {
  if (!tronAddress || !tronAddress.startsWith('T')) return { trxRaw: 0n, usdtTrc20Raw: 0n };
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const headers: Record<string, string> = {};
    if (apiKey?.trim()) headers['TRON-PRO-API-KEY'] = apiKey.trim();
    const res = await fetch(`https://api.trongrid.io/v1/accounts/${encodeURIComponent(tronAddress)}`, {
      headers,
      signal: controller.signal,
    });
    clearTimeout(timer);
    if (!res.ok) return { trxRaw: 0n, usdtTrc20Raw: 0n };
    const body = (await res.json()) as {
      data?: Array<{ balance?: number; trc20?: Array<Record<string, string>> }>;
    };
    const acct = body.data?.[0];
    if (!acct) return { trxRaw: 0n, usdtTrc20Raw: 0n };
    const trxRaw = BigInt(Math.max(0, Math.floor(acct.balance ?? 0)));
    let usdtTrc20Raw = 0n;
    if (Array.isArray(acct.trc20)) {
      for (const item of acct.trc20) {
        if (item[TRON_USDT_CONTRACT]) {
          usdtTrc20Raw = BigInt(item[TRON_USDT_CONTRACT]);
          break;
        }
      }
    }
    return { trxRaw, usdtTrc20Raw };
  } catch {
    return { trxRaw: 0n, usdtTrc20Raw: 0n };
  }
}

function decodeAbiString(hex: string): string {
  const clean = hex.replace(/^0x/i, '');
  if (clean.length < 64) return '';
  // Bytes32 fallback (e.g. MKR)
  if (clean.length === 64) {
    const bytes: number[] = [];
    for (let i = 0; i < 64; i += 2) {
      const b = parseInt(clean.slice(i, i + 2), 16);
      if (b !== 0) bytes.push(b);
    }
    return new TextDecoder().decode(new Uint8Array(bytes)).trim();
  }
  if (clean.length >= 128) {
    const len = parseInt(clean.slice(64, 128), 16);
    const dataHex = clean.slice(128, 128 + len * 2);
    const bytes = new Uint8Array(dataHex.length / 2);
    for (let i = 0; i < bytes.length; i++) bytes[i] = parseInt(dataHex.slice(i * 2, i * 2 + 2), 16);
    return new TextDecoder().decode(bytes).trim();
  }
  return '';
}

export async function fetchErc20Metadata(
  network: NetworkConfig,
  tokenAddress: string,
): Promise<{ symbol: string; decimals: number }> {
  const [symHex, decHex] = (await Promise.all([
    rpcCall(network, 'eth_call', [{ to: tokenAddress, data: '0x95d89b41' }, 'latest'], true),
    rpcCall(network, 'eth_call', [{ to: tokenAddress, data: '0x313ce567' }, 'latest'], true),
  ])) as [string, string];
  const symbol = decodeAbiString(symHex || '') || 'TOKEN';
  const decimals = decHex && decHex !== '0x' ? Number(BigInt(decHex)) : 18;
  return { symbol: symbol.slice(0, 16), decimals: Math.min(36, Math.max(0, decimals)) };
}

export async function fetchCustomTokenBalances(
  network: NetworkConfig,
  ownerAddress: string,
  tokenAddresses: string[],
  bypassCache = false,
): Promise<bigint[]> {
  if (!tokenAddresses.length) return [];
  const calls = tokenAddresses.map((target) => ({ target, callData: encodeBalanceOf(ownerAddress) }));
  try {
    const raw = (await rpcCall(
      network,
      'eth_call',
      [{ to: MULTICALL3_ADDRESS, data: encodeAggregate3(calls) }, 'latest'],
      bypassCache,
    )) as string;
    const decoded = decodeAggregate3Uint256(raw);
    if (decoded.length === tokenAddresses.length) return decoded;
  } catch {
    // fallback
  }
  return Promise.all(
    tokenAddresses.map(async (addr) => {
      try {
        const h = (await rpcCall(
          network,
          'eth_call',
          [{ to: addr, data: encodeBalanceOf(ownerAddress) }, 'latest'],
          bypassCache,
        )) as string;
        return h && h.startsWith('0x') && h.length > 2 ? BigInt(h) : 0n;
      } catch {
        return 0n;
      }
    }),
  );
}
