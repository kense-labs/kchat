import { chacha20poly1305 } from '@noble/ciphers/chacha';
import { pbkdf2 } from '@noble/hashes/pbkdf2';
import { sha256 } from '@noble/hashes/sha256';
import { bytesToHex, hexToBytes, utf8ToBytes } from '@noble/hashes/utils';

export const KDF_ROUNDS = 600_000;
const KCB_MAGIC = 'KCB1';
const KCW_MAGIC = 'KCW1';
const KCB_TOTAL_LEN = 148;
const KCW_RECORD_LEN = 80;

export interface EncryptedVaultBlob {
  version: 'KCV1';
  kdf: 'PBKDF2-SHA256';
  iterations: number;
  saltB64: string;
  ivB64: string;
  ciphertextB64: string;
}

export interface VaultSecretPayload {
  mnemonics: Array<{ id: string; phrase: string; nextIndex: number }>;
  importedKeys: Array<{
    id: string;
    name: string;
    source: 'privateKey' | 'kcb';
    privKeyHex: string;
    kcbScopeHex?: string;
  }>;
}

export function zeroize(buf: Uint8Array | null | undefined): void {
  if (buf) buf.fill(0);
}

export function randomBytes(len: number): Uint8Array {
  const out = new Uint8Array(len);
  crypto.getRandomValues(out);
  return out;
}

function toB64(bytes: Uint8Array): string {
  let s = '';
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s);
}

function fromB64(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function deriveAesKey(password: string, salt: Uint8Array, iterations: number): Promise<CryptoKey> {
  const baseKey = await crypto.subtle.importKey(
    'raw',
    utf8ToBytes(password) as BufferSource,
    'PBKDF2',
    false,
    ['deriveKey'],
  );
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt: salt as BufferSource, iterations, hash: 'SHA-256' },
    baseKey,
    { name: 'AES-GCM', length: 256 },
    true,
    ['encrypt', 'decrypt'],
  );
}

export async function exportSessionKeyB64(key: CryptoKey): Promise<string> {
  const raw = new Uint8Array(await crypto.subtle.exportKey('raw', key));
  try {
    return toB64(raw);
  } finally {
    zeroize(raw);
  }
}

export async function importSessionKeyB64(b64: string): Promise<CryptoKey> {
  const raw = fromB64(b64);
  try {
    return await crypto.subtle.importKey('raw', raw as BufferSource, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
  } finally {
    zeroize(raw);
  }
}

export async function encryptVault(
  payload: VaultSecretPayload,
  password: string,
  iterations = KDF_ROUNDS,
): Promise<{ blob: EncryptedVaultBlob; sessionKey: CryptoKey }> {
  const salt = randomBytes(16);
  const iv = randomBytes(12);
  const sessionKey = await deriveAesKey(password, salt, iterations);
  const plain = utf8ToBytes(JSON.stringify(payload));
  try {
    const ct = new Uint8Array(
      await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv as BufferSource }, sessionKey, plain as BufferSource),
    );
    return {
      blob: {
        version: 'KCV1',
        kdf: 'PBKDF2-SHA256',
        iterations,
        saltB64: toB64(salt),
        ivB64: toB64(iv),
        ciphertextB64: toB64(ct),
      },
      sessionKey,
    };
  } finally {
    zeroize(plain);
  }
}

export async function decryptVaultWithPassword(
  blob: EncryptedVaultBlob,
  password: string,
): Promise<{ payload: VaultSecretPayload; sessionKey: CryptoKey }> {
  if (blob.version !== 'KCV1') throw new Error('Unsupported vault version');
  const salt = fromB64(blob.saltB64);
  const iv = fromB64(blob.ivB64);
  const ct = fromB64(blob.ciphertextB64);
  const sessionKey = await deriveAesKey(password, salt, blob.iterations);
  let plain: Uint8Array | null = null;
  try {
    plain = new Uint8Array(
      await crypto.subtle.decrypt({ name: 'AES-GCM', iv: iv as BufferSource }, sessionKey, ct as BufferSource),
    );
    const json = new TextDecoder().decode(plain);
    return { payload: JSON.parse(json) as VaultSecretPayload, sessionKey };
  } catch {
    throw new Error('Incorrect wallet password');
  } finally {
    zeroize(plain);
  }
}

export async function decryptVaultWithSessionKey(
  blob: EncryptedVaultBlob,
  sessionKey: CryptoKey,
): Promise<VaultSecretPayload> {
  const iv = fromB64(blob.ivB64);
  const ct = fromB64(blob.ciphertextB64);
  let plain: Uint8Array | null = null;
  try {
    plain = new Uint8Array(
      await crypto.subtle.decrypt({ name: 'AES-GCM', iv: iv as BufferSource }, sessionKey, ct as BufferSource),
    );
    return JSON.parse(new TextDecoder().decode(plain)) as VaultSecretPayload;
  } finally {
    zeroize(plain);
  }
}

export async function reencryptVaultWithSessionKey(
  blob: EncryptedVaultBlob,
  payload: VaultSecretPayload,
  sessionKey: CryptoKey,
): Promise<EncryptedVaultBlob> {
  const iv = randomBytes(12);
  const plain = utf8ToBytes(JSON.stringify(payload));
  try {
    const ct = new Uint8Array(
      await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv as BufferSource }, sessionKey, plain as BufferSource),
    );
    return { ...blob, ivB64: toB64(iv), ciphertextB64: toB64(ct) };
  } finally {
    zeroize(plain);
  }
}

// ---- KChat Desktop/Mobile .kcb (148-byte KCB1 + KCW1) Bidirectional Interop ----

export function kcbScopeId(serverUrl: string, orgId: string, platform: string): string {
  const cleanServer = serverUrl.replace(/\/+$/, '');
  const raw = utf8ToBytes(`KChat native wallet v1\n${platform}\n${cleanServer}\n${orgId}`);
  return bytesToHex(sha256(raw));
}

export function isValidKcbBytes(bytes: Uint8Array): boolean {
  if (bytes.length !== KCB_TOTAL_LEN) return false;
  const h1 = new TextDecoder().decode(bytes.subarray(0, 4));
  const h2 = new TextDecoder().decode(bytes.subarray(68, 72));
  return h1 === KCB_MAGIC && h2 === KCW_MAGIC;
}

export function decryptKcbBackup(
  backup: Uint8Array,
  password: string,
  rounds = KDF_ROUNDS,
): { privKeyHex: string; scopeHex: string } {
  if (!isValidKcbBytes(backup)) {
    throw new Error('Invalid KChat .kcb backup file (expected 148-byte KCB1/KCW1 format)');
  }
  const scopeBytes = backup.subarray(4, 68);
  const scopeHex = new TextDecoder().decode(scopeBytes);
  const salt = backup.subarray(72, 88);
  const nonce = backup.subarray(88, 100);
  const ctAndTag = backup.subarray(100, 148);
  const wrapping = pbkdf2(sha256, utf8ToBytes(password), salt, { c: rounds, dkLen: 32 });
  let priv: Uint8Array | null = null;
  try {
    const aead = chacha20poly1305(wrapping, nonce, scopeBytes);
    priv = aead.decrypt(ctAndTag);
    if (priv.length !== 32) throw new Error('Invalid decrypted key length');
    return { privKeyHex: bytesToHex(priv), scopeHex };
  } catch {
    throw new Error('Failed to decrypt .kcb backup: incorrect password or corrupted file');
  } finally {
    zeroize(wrapping);
    zeroize(priv);
  }
}

export function encryptKcbBackup(
  privKeyHex: string,
  password: string,
  serverUrl: string,
  orgId = '100001',
  platform = 'desktop',
  rounds = KDF_ROUNDS,
): Uint8Array {
  const priv = hexToBytes(privKeyHex.replace(/^0x/, ''));
  if (priv.length !== 32) throw new Error('Private key must be 32 bytes');
  const scopeHex = kcbScopeId(serverUrl, orgId, platform);
  const scopeBytes = utf8ToBytes(scopeHex);
  const salt = randomBytes(16);
  const nonce = randomBytes(12);
  const wrapping = pbkdf2(sha256, utf8ToBytes(password), salt, { c: rounds, dkLen: 32 });
  try {
    const aead = chacha20poly1305(wrapping, nonce, scopeBytes);
    const ctAndTag = aead.encrypt(priv);
    const out = new Uint8Array(KCB_TOTAL_LEN);
    out.set(utf8ToBytes(KCB_MAGIC), 0);
    out.set(scopeBytes, 4);
    out.set(utf8ToBytes(KCW_MAGIC), 68);
    out.set(salt, 72);
    out.set(nonce, 88);
    out.set(ctAndTag, 100);
    if (out.length - 68 !== KCW_RECORD_LEN) throw new Error('Unexpected KCW1 length');
    return out;
  } finally {
    zeroize(priv);
    zeroize(wrapping);
  }
}
