import { describe, expect, it } from 'vitest';
import { deriveFromMnemonic } from '../src/core/keyring';
import {
  encodeTrc20TransferParam,
  isValidTronAddress,
  signTronTxId,
  tronBase58ToHex41,
  tronHex41ToBase58,
} from '../src/core/tron';

const TEST_MNEMONIC = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

describe('TRON address, TRC-20 encoding & txID signing', () => {
  it('validates and roundtrips TRON Base58Check <-> 41-prefixed hex', () => {
    const { tronAddress } = deriveFromMnemonic(TEST_MNEMONIC, 0);
    expect(isValidTronAddress(tronAddress)).toBe(true);
    expect(isValidTronAddress('TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t')).toBe(true);
    expect(isValidTronAddress('0x9858EfFD232B4033E47d90003D41EC34EcaEda94')).toBe(false);
    expect(isValidTronAddress('TInvalidChecksum111111111111111111')).toBe(false);

    const hex41 = tronBase58ToHex41(tronAddress);
    expect(hex41.startsWith('41')).toBe(true);
    expect(hex41.length).toBe(42);
    expect(tronHex41ToBase58(hex41)).toBe(tronAddress);
  });

  it('encodes TRC-20 transfer parameters (64-byte ABI words) and signs 32-byte txID', () => {
    const { tronPrivKey, tronAddress } = deriveFromMnemonic(TEST_MNEMONIC, 0);
    const param = encodeTrc20TransferParam(tronAddress, 25_000_000n);
    expect(param.length).toBe(128);
    expect(param.endsWith((25_000_000n).toString(16).padStart(64, '0'))).toBe(true);

    const fakeTxId = 'a'.repeat(64);
    const sig = signTronTxId(tronPrivKey, fakeTxId);
    expect(sig.length).toBe(130); // 65 bytes hex
    const v = parseInt(sig.slice(128, 130), 16);
    expect(v === 27 || v === 28).toBe(true);
  });
});
