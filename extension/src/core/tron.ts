import { secp256k1 } from '@noble/curves/secp256k1';
import { sha256 } from '@noble/hashes/sha256';
import { bytesToHex, hexToBytes } from '@noble/hashes/utils';
import { base58check } from '@scure/base';
import { TRON_USDT_CONTRACT } from './networks';

const b58check = base58check(sha256);

export const DEFAULT_TRON_API = 'https://api.trongrid.io';

export function isValidTronAddress(addr: string): boolean {
  if (!addr || !addr.startsWith('T') || addr.length !== 34) return false;
  try {
    const raw = b58check.decode(addr);
    return raw.length === 21 && raw[0] === 0x41;
  } catch {
    return false;
  }
}

export function tronBase58ToHex41(addr: string): string {
  const raw = b58check.decode(addr);
  if (raw.length !== 21 || raw[0] !== 0x41) throw new Error('Invalid TRON Base58Check address');
  return bytesToHex(raw);
}

export function tronHex41ToBase58(hex41: string): string {
  const raw = hexToBytes(hex41.replace(/^0x/i, ''));
  if (raw.length !== 21 || raw[0] !== 0x41) throw new Error('Invalid 21-byte TRON hex address');
  return b58check.encode(raw);
}

export function encodeTrc20TransferParam(toTronAddress: string, amountMinor: bigint): string {
  const toHex41 = tronBase58ToHex41(toTronAddress);
  // ABI address is 20 bytes without 0x41 prefix, left-padded to 32 bytes
  const addrWord = toHex41.slice(2).padStart(64, '0');
  const amtWord = amountMinor.toString(16).padStart(64, '0');
  return addrWord + amtWord;
}

export function signTronTxId(privKey: Uint8Array, txIdHex: string): string {
  const digest = hexToBytes(txIdHex.replace(/^0x/i, ''));
  if (digest.length !== 32) throw new Error('Invalid TRON txID length');
  const sig = secp256k1.sign(digest, privKey, { lowS: true });
  const out = new Uint8Array(65);
  out.set(sig.toCompactRawBytes(), 0);
  out[64] = (sig.recovery ?? 0) + 27;
  return bytesToHex(out);
}

async function tronPost(
  path: string,
  body: Record<string, unknown>,
  apiBase = DEFAULT_TRON_API,
  apiKey?: string,
): Promise<Record<string, unknown>> {
  const base = (apiBase || DEFAULT_TRON_API).replace(/\/+$/, '');
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  if (apiKey?.trim()) headers['TRON-PRO-API-KEY'] = apiKey.trim();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const res = await fetch(`${base}${path}`, {
      method: 'POST',
      headers,
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error(`TRON API HTTP ${res.status}`);
    return (await res.json()) as Record<string, unknown>;
  } finally {
    clearTimeout(timer);
  }
}

export async function sendTrx(params: {
  privKey: Uint8Array;
  fromTronAddress: string;
  toTronAddress: string;
  amountSun: bigint;
  apiBase?: string;
  apiKey?: string;
}): Promise<string> {
  if (!isValidTronAddress(params.toTronAddress)) throw new Error('Invalid TRON recipient address');
  if (params.amountSun <= 0n) throw new Error('Amount must be greater than zero');

  const tx = await tronPost(
    '/wallet/createtransaction',
    {
      owner_address: tronBase58ToHex41(params.fromTronAddress),
      to_address: tronBase58ToHex41(params.toTronAddress),
      amount: Number(params.amountSun),
    },
    params.apiBase,
    params.apiKey,
  );
  if (tx.Error) throw new Error(String(tx.Error));
  const txID = String(tx.txID ?? '');
  if (!txID) throw new Error('TRON node did not return txID');

  const signature = signTronTxId(params.privKey, txID);
  const broadcast = await tronPost(
    '/wallet/broadcasttransaction',
    { ...tx, signature: [signature] },
    params.apiBase,
    params.apiKey,
  );
  if (!broadcast.result) {
    const msg = typeof broadcast.message === 'string' ? broadcast.message : 'TRON broadcast failed';
    throw new Error(msg);
  }
  return txID;
}

export async function sendTrc20Usdt(params: {
  privKey: Uint8Array;
  fromTronAddress: string;
  toTronAddress: string;
  amountMinor: bigint;
  contractAddress?: string;
  apiBase?: string;
  apiKey?: string;
}): Promise<string> {
  if (!isValidTronAddress(params.toTronAddress)) throw new Error('Invalid TRON recipient address');
  if (params.amountMinor <= 0n) throw new Error('Amount must be greater than zero');

  const trigger = await tronPost(
    '/wallet/triggersmartcontract',
    {
      owner_address: tronBase58ToHex41(params.fromTronAddress),
      contract_address: tronBase58ToHex41(params.contractAddress || TRON_USDT_CONTRACT),
      function_selector: 'transfer(address,uint256)',
      parameter: encodeTrc20TransferParam(params.toTronAddress, params.amountMinor),
      fee_limit: 40_000_000, // 40 TRX max energy fee
    },
    params.apiBase,
    params.apiKey,
  );
  const resultObj = trigger.result as { result?: boolean; message?: string } | undefined;
  const tx = trigger.transaction as Record<string, unknown> | undefined;
  if (!resultObj?.result || !tx?.txID) {
    throw new Error(resultObj?.message || 'Failed to build TRC-20 transfer transaction');
  }
  const txID = String(tx.txID);
  const signature = signTronTxId(params.privKey, txID);
  const broadcast = await tronPost(
    '/wallet/broadcasttransaction',
    { ...tx, signature: [signature] },
    params.apiBase,
    params.apiKey,
  );
  if (!broadcast.result) {
    throw new Error(typeof broadcast.message === 'string' ? broadcast.message : 'TRC-20 broadcast failed');
  }
  return txID;
}
