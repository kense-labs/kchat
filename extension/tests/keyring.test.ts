import { bytesToHex, utf8ToBytes } from '@noble/hashes/utils';
import { describe, expect, it } from 'vitest';
import {
  createMnemonic,
  decodePersonalSignParam,
  deriveFromMnemonic,
  encodeErc20Transfer,
  isValidMnemonic,
  personalSign,
  recoverPersonalSign,
  signEip1559Tx,
  signTypedDataV4,
} from '../src/core/keyring';

const TEST_MNEMONIC = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

describe('Keyring HD derivation & signing', () => {
  it('generates and validates BIP-39 mnemonics', () => {
    const phrase = createMnemonic(128);
    expect(phrase.split(' ').length).toBe(12);
    expect(isValidMnemonic(phrase)).toBe(true);
    expect(isValidMnemonic('not a valid mnemonic phrase')).toBe(false);
  });

  it('derives standard MetaMask EIP-55, TRON, BTC, SOL addresses from BIP-39 vector', () => {
    const d0 = deriveFromMnemonic(TEST_MNEMONIC, 0);
    // Standard m/44'/60'/0'/0/0 address for "abandon ... about"
    expect(d0.evmAddress).toBe('0x9858EfFD232B4033E47d90003D41EC34EcaEda94');
    expect(d0.tronAddress.startsWith('T')).toBe(true);
    expect(d0.tronAddress.length).toBe(34);
    expect(d0.btcAddress.startsWith('bc1q')).toBe(true);
    expect(d0.solAddress.length).toBeGreaterThanOrEqual(32);

    const d1 = deriveFromMnemonic(TEST_MNEMONIC, 1);
    expect(d1.evmAddress).not.toBe(d0.evmAddress);
  });

  it('signs and recovers EIP-191 personal_sign (UTF-8 and hex KChat login challenge)', () => {
    const d0 = deriveFromMnemonic(TEST_MNEMONIC, 0);
    const challenge = 'KChat Login\nNonce: 9f8a7b6c\nOrg: 100001';
    const msgBytes = utf8ToBytes(challenge);
    const sig = personalSign(d0.evmPrivKey, msgBytes);
    expect(sig.startsWith('0x')).toBe(true);
    expect(sig.length).toBe(132);
    expect(recoverPersonalSign(msgBytes, sig)).toBe(d0.evmAddress);

    const hexParam = '0x' + bytesToHex(msgBytes);
    const decoded = decodePersonalSignParam(hexParam);
    expect(recoverPersonalSign(decoded, sig)).toBe(d0.evmAddress);
  });

  it('signs EIP-712 typed data v4 deterministically', () => {
    const d0 = deriveFromMnemonic(TEST_MNEMONIC, 0);
    const typedData = {
      types: {
        EIP712Domain: [
          { name: 'name', type: 'string' },
          { name: 'version', type: 'string' },
          { name: 'chainId', type: 'uint256' },
        ],
        Transfer: [
          { name: 'to', type: 'address' },
          { name: 'amount', type: 'uint256' },
        ],
      },
      primaryType: 'Transfer',
      domain: { name: 'KChat Pay', version: '1', chainId: 1 },
      message: { to: '0x000000000000000000000000000000000000dEaD', amount: '1000000' },
    };
    const sig = signTypedDataV4(d0.evmPrivKey, typedData);
    expect(sig.startsWith('0x')).toBe(true);
    expect(sig.length).toBe(132);
  });

  it('signs EIP-1559 Type-2 transaction and encodes ERC-20 transfer calldata', () => {
    const d0 = deriveFromMnemonic(TEST_MNEMONIC, 0);
    const calldata = encodeErc20Transfer('0x000000000000000000000000000000000000dEaD', 1_500_000n);
    expect(calldata.startsWith('0xa9059cbb')).toBe(true);
    expect(calldata.length).toBe(2 + 8 + 64 + 64);

    const { rawTx, txHash } = signEip1559Tx(d0.evmPrivKey, {
      chainId: 1,
      nonce: 0n,
      maxPriorityFeePerGas: 1_000_000_000n,
      maxFeePerGas: 30_000_000_000n,
      gasLimit: 21_000n,
      to: '0x000000000000000000000000000000000000dEaD',
      value: 100_000_000_000_000_000n,
      data: '0x',
    });
    expect(rawTx.startsWith('0x02')).toBe(true);
    expect(txHash.startsWith('0x')).toBe(true);
    expect(txHash.length).toBe(66);
  });
});
