import { secp256k1 } from '@noble/curves/secp256k1';
import { ed25519 } from '@noble/curves/ed25519';
import { keccak_256 } from '@noble/hashes/sha3';
import { sha256 } from '@noble/hashes/sha256';
import { ripemd160 } from '@noble/hashes/ripemd160';
import { bytesToHex, concatBytes, hexToBytes, utf8ToBytes } from '@noble/hashes/utils';
import { base58, base58check, bech32 } from '@scure/base';
import { HDKey } from '@scure/bip32';
import { generateMnemonic, mnemonicToSeedSync, validateMnemonic } from '@scure/bip39';
import { wordlist } from '@scure/bip39/wordlists/english';
import { zeroize } from './vault';

const b58check = base58check(sha256);

export function createMnemonic(strength: 128 | 256 = 128): string {
  return generateMnemonic(wordlist, strength);
}

export function isValidMnemonic(phrase: string): boolean {
  return validateMnemonic(phrase.trim().replace(/\s+/g, ' '), wordlist);
}

export function toChecksumAddress(rawHex40: string): string {
  const lower = rawHex40.replace(/^0x/i, '').toLowerCase();
  if (lower.length !== 40) throw new Error('Invalid EVM address length');
  const hash = bytesToHex(keccak_256(utf8ToBytes(lower)));
  let out = '0x';
  for (let i = 0; i < 40; i++) {
    out += parseInt(hash[i], 16) >= 8 ? lower[i].toUpperCase() : lower[i];
  }
  return out;
}

export function evmAddressFromPrivKey(privKey: Uint8Array): string {
  const pubUncompressed = secp256k1.getPublicKey(privKey, false); // 65 bytes (0x04 || x || y)
  const hash = keccak_256(pubUncompressed.subarray(1));
  return toChecksumAddress(bytesToHex(hash.subarray(12)));
}

export function tronAddressFromPrivKey(privKey: Uint8Array): string {
  const pubUncompressed = secp256k1.getPublicKey(privKey, false);
  const hash = keccak_256(pubUncompressed.subarray(1));
  const addr21 = new Uint8Array(21);
  addr21[0] = 0x41;
  addr21.set(hash.subarray(12), 1);
  return b58check.encode(addr21);
}

export function btcBech32AddressFromPrivKey(privKey: Uint8Array): string {
  const pubCompressed = secp256k1.getPublicKey(privKey, true);
  const hash160 = ripemd160(sha256(pubCompressed));
  const words = [0, ...bech32.toWords(hash160)];
  return bech32.encode('bc', words);
}

export function solAddressFromSeedBytes(seed32: Uint8Array): string {
  const pub = ed25519.getPublicKey(seed32);
  return base58.encode(pub);
}

export interface DerivedKeys {
  evmPrivKey: Uint8Array;
  tronPrivKey: Uint8Array;
  evmAddress: string;
  tronAddress: string;
  btcAddress: string;
  solAddress: string;
}

export function deriveFromMnemonic(phrase: string, index = 0): DerivedKeys {
  const seed = mnemonicToSeedSync(phrase.trim().replace(/\s+/g, ' '));
  try {
    const root = HDKey.fromMasterSeed(seed);
    const evmNode = root.derive(`m/44'/60'/0'/0/${index}`);
    const tronNode = root.derive(`m/44'/195'/0'/0/${index}`);
    const btcNode = root.derive(`m/84'/0'/0'/0/${index}`);
    if (!evmNode.privateKey || !tronNode.privateKey || !btcNode.privateKey) {
      throw new Error('Failed to derive HD private keys');
    }
    const solSeed = sha256(concatBytes(utf8ToBytes(`kchat-sol-v1:${index}:`), seed.subarray(0, 32)));
    const evmPrivKey = new Uint8Array(evmNode.privateKey);
    const tronPrivKey = new Uint8Array(tronNode.privateKey);
    const btcPriv = new Uint8Array(btcNode.privateKey);
    try {
      return {
        evmPrivKey,
        tronPrivKey,
        evmAddress: evmAddressFromPrivKey(evmPrivKey),
        tronAddress: tronAddressFromPrivKey(tronPrivKey),
        btcAddress: btcBech32AddressFromPrivKey(btcPriv),
        solAddress: solAddressFromSeedBytes(solSeed),
      };
    } finally {
      zeroize(btcPriv);
      zeroize(solSeed);
    }
  } finally {
    zeroize(seed);
  }
}

export function deriveFromSinglePrivKey(privKeyHex: string): {
  evmAddress: string;
  tronAddress: string;
  btcAddress: string;
} {
  const clean = privKeyHex.trim().replace(/^0x/i, '');
  if (!/^[0-9a-fA-F]{64}$/.test(clean)) throw new Error('Invalid 32-byte hex private key');
  const priv = hexToBytes(clean);
  try {
    return {
      evmAddress: evmAddressFromPrivKey(priv),
      tronAddress: tronAddressFromPrivKey(priv),
      btcAddress: btcBech32AddressFromPrivKey(priv),
    };
  } finally {
    zeroize(priv);
  }
}

// ---- EIP-191 personal_sign ----

export function personalSignHash(message: Uint8Array): Uint8Array {
  const prefix = utf8ToBytes(`\x19Ethereum Signed Message:\n${message.length}`);
  return keccak_256(concatBytes(prefix, message));
}

export function decodePersonalSignParam(param: string): Uint8Array {
  if (/^0x[0-9a-fA-F]*$/.test(param) && param.length % 2 === 0) {
    return hexToBytes(param.slice(2));
  }
  return utf8ToBytes(param);
}

export function personalSign(privKey: Uint8Array, message: Uint8Array): string {
  const digest = personalSignHash(message);
  const sig = secp256k1.sign(digest, privKey, { lowS: true });
  const out = new Uint8Array(65);
  out.set(sig.toCompactRawBytes(), 0);
  out[64] = (sig.recovery ?? 0) + 27;
  return '0x' + bytesToHex(out);
}

export function recoverPersonalSign(message: Uint8Array, sigHex: string): string {
  const raw = hexToBytes(sigHex.replace(/^0x/i, ''));
  if (raw.length !== 65) throw new Error('Invalid 65-byte signature');
  const v = raw[64];
  const recovery = v >= 27 ? v - 27 : v;
  const digest = personalSignHash(message);
  const sig = secp256k1.Signature.fromCompact(raw.subarray(0, 64)).addRecoveryBit(recovery);
  const pub = sig.recoverPublicKey(digest).toRawBytes(false);
  const hash = keccak_256(pub.subarray(1));
  return toChecksumAddress(bytesToHex(hash.subarray(12)));
}

// ---- Minimal EIP-712 signTypedData_v4 ----

interface TypedDataField {
  name: string;
  type: string;
}

interface Eip712Payload {
  types: Record<string, TypedDataField[]>;
  primaryType: string;
  domain: Record<string, unknown>;
  message: Record<string, unknown>;
}

function pad32(bytes: Uint8Array): Uint8Array {
  const out = new Uint8Array(32);
  out.set(bytes.subarray(0, 32), 32 - Math.min(32, bytes.length));
  return out;
}

function encodeUint256(val: unknown): Uint8Array {
  const bi = typeof val === 'bigint' ? val : BigInt(String(val ?? '0'));
  const masked = bi < 0n ? (1n << 256n) + bi : bi;
  const hex = masked.toString(16).padStart(64, '0');
  return hexToBytes(hex.slice(-64));
}

function encodeType(primaryType: string, types: Record<string, TypedDataField[]>): string {
  const deps = new Set<string>();
  const visit = (t: string) => {
    if (deps.has(t) || !types[t]) return;
    deps.add(t);
    for (const f of types[t]) {
      const base = f.type.replace(/\[.*\]$/, '');
      if (types[base]) visit(base);
    }
  };
  visit(primaryType);
  deps.delete(primaryType);
  const ordered = [primaryType, ...Array.from(deps).sort()];
  return ordered
    .map((t) => `${t}(${(types[t] ?? []).map((f) => `${f.type} ${f.name}`).join(',')})`)
    .join('');
}

function encodeValue(type: string, val: unknown, types: Record<string, TypedDataField[]>): Uint8Array {
  if (type.endsWith(']')) {
    const base = type.slice(0, type.lastIndexOf('['));
    const arr = Array.isArray(val) ? val : [];
    return keccak_256(concatBytes(...arr.map((el) => encodeValue(base, el, types))));
  }
  if (types[type]) {
    return hashStruct(type, (val ?? {}) as Record<string, unknown>, types);
  }
  if (type === 'string') return keccak_256(utf8ToBytes(String(val ?? '')));
  if (type === 'bytes') {
    const s = String(val ?? '0x');
    return keccak_256(s.startsWith('0x') ? hexToBytes(s.slice(2)) : utf8ToBytes(s));
  }
  if (type === 'bool') return encodeUint256(val ? 1n : 0n);
  if (type === 'address') return pad32(hexToBytes(String(val ?? '').replace(/^0x/i, '').padStart(40, '0')));
  if (type.startsWith('bytes')) {
    const raw = hexToBytes(String(val ?? '0x').replace(/^0x/i, ''));
    const out = new Uint8Array(32);
    out.set(raw.subarray(0, 32), 0);
    return out;
  }
  if (type.startsWith('uint') || type.startsWith('int')) return encodeUint256(val);
  return pad32(utf8ToBytes(String(val ?? '')));
}

function hashStruct(
  primaryType: string,
  data: Record<string, unknown>,
  types: Record<string, TypedDataField[]>,
): Uint8Array {
  const typeHash = keccak_256(utf8ToBytes(encodeType(primaryType, types)));
  const fields = types[primaryType] ?? [];
  const encoded = fields.map((f) => encodeValue(f.type, data[f.name], types));
  return keccak_256(concatBytes(typeHash, ...encoded));
}

export function signTypedDataV4(privKey: Uint8Array, typedData: Eip712Payload | string): string {
  const parsed: Eip712Payload = typeof typedData === 'string' ? JSON.parse(typedData) : typedData;
  const domainHash = hashStruct('EIP712Domain', parsed.domain ?? {}, parsed.types);
  const msgHash = hashStruct(parsed.primaryType, parsed.message ?? {}, parsed.types);
  const digest = keccak_256(concatBytes(new Uint8Array([0x19, 0x01]), domainHash, msgHash));
  const sig = secp256k1.sign(digest, privKey, { lowS: true });
  const out = new Uint8Array(65);
  out.set(sig.toCompactRawBytes(), 0);
  out[64] = (sig.recovery ?? 0) + 27;
  return '0x' + bytesToHex(out);
}

// ---- Minimal RLP + EIP-1559 (Type 2) Transaction Signing ----

type RlpInput = Uint8Array | RlpInput[];

function intToMinBytes(n: bigint): Uint8Array {
  if (n === 0n) return new Uint8Array(0);
  let hex = n.toString(16);
  if (hex.length % 2 !== 0) hex = '0' + hex;
  return hexToBytes(hex);
}

function encodeRlpLength(len: number, offset: number): Uint8Array {
  if (len < 56) return new Uint8Array([offset + len]);
  const lenBytes = intToMinBytes(BigInt(len));
  return concatBytes(new Uint8Array([offset + 55 + lenBytes.length]), lenBytes);
}

export function rlpEncode(input: RlpInput): Uint8Array {
  if (input instanceof Uint8Array) {
    if (input.length === 1 && input[0] < 0x80) return input;
    return concatBytes(encodeRlpLength(input.length, 0x80), input);
  }
  const encoded = concatBytes(...input.map(rlpEncode));
  return concatBytes(encodeRlpLength(encoded.length, 0xc0), encoded);
}

export interface EvmTxParams {
  chainId: number;
  nonce: bigint;
  maxPriorityFeePerGas: bigint;
  maxFeePerGas: bigint;
  gasLimit: bigint;
  to?: string;
  value: bigint;
  data?: string;
}

export function signEip1559Tx(privKey: Uint8Array, tx: EvmTxParams): { rawTx: string; txHash: string } {
  const toBytes = tx.to ? hexToBytes(tx.to.replace(/^0x/i, '')) : new Uint8Array(0);
  const dataBytes = tx.data && tx.data !== '0x' ? hexToBytes(tx.data.replace(/^0x/i, '')) : new Uint8Array(0);
  const unsignedFields: RlpInput[] = [
    intToMinBytes(BigInt(tx.chainId)),
    intToMinBytes(tx.nonce),
    intToMinBytes(tx.maxPriorityFeePerGas),
    intToMinBytes(tx.maxFeePerGas),
    intToMinBytes(tx.gasLimit),
    toBytes,
    intToMinBytes(tx.value),
    dataBytes,
    [], // accessList
  ];
  const unsignedPayload = concatBytes(new Uint8Array([0x02]), rlpEncode(unsignedFields));
  const digest = keccak_256(unsignedPayload);
  const sig = secp256k1.sign(digest, privKey, { lowS: true });
  const r = intToMinBytes(sig.r);
  const s = intToMinBytes(sig.s);
  const yParity = intToMinBytes(BigInt(sig.recovery ?? 0));
  const signedPayload = concatBytes(new Uint8Array([0x02]), rlpEncode([...unsignedFields, yParity, r, s]));
  return {
    rawTx: '0x' + bytesToHex(signedPayload),
    txHash: '0x' + bytesToHex(keccak_256(signedPayload)),
  };
}

// Encode ERC-20 transfer(address,uint256) calldata
export function encodeErc20Transfer(toAddress: string, amountMinor: bigint): string {
  const selector = 'a9059cbb';
  const addr = toAddress.replace(/^0x/i, '').toLowerCase().padStart(64, '0');
  const amt = amountMinor.toString(16).padStart(64, '0');
  return '0x' + selector + addr + amt;
}
