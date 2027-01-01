import { describe, expect, it } from 'vitest';
import {
  decryptKcbBackup,
  decryptVaultWithPassword,
  decryptVaultWithSessionKey,
  encryptKcbBackup,
  encryptVault,
  exportSessionKeyB64,
  importSessionKeyB64,
  isValidKcbBytes,
  kcbScopeId,
  reencryptVaultWithSessionKey,
  type VaultSecretPayload,
} from '../src/core/vault';

const TEST_ROUNDS = 1_000; // fast rounds for unit tests; production uses KDF_ROUNDS = 600_000

describe('Vault KCV1 & KChat .kcb interop', () => {
  it('encrypts, decrypts, exports session key, and re-encrypts KCV1 vault', async () => {
    const payload: VaultSecretPayload = {
      mnemonics: [{ id: 'm1', phrase: 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about', nextIndex: 1 }],
      importedKeys: [],
    };
    const { blob, sessionKey } = await encryptVault(payload, 'StrongPass123!', TEST_ROUNDS);
    expect(blob.version).toBe('KCV1');

    const { payload: decrypted } = await decryptVaultWithPassword(blob, 'StrongPass123!');
    expect(decrypted).toEqual(payload);

    await expect(decryptVaultWithPassword(blob, 'WrongPass!')).rejects.toThrow('Incorrect wallet password');

    const exported = await exportSessionKeyB64(sessionKey);
    const restored = await importSessionKeyB64(exported);
    const viaSession = await decryptVaultWithSessionKey(blob, restored);
    expect(viaSession).toEqual(payload);

    payload.mnemonics[0].nextIndex = 2;
    const updatedBlob = await reencryptVaultWithSessionKey(blob, payload, restored);
    const updated = await decryptVaultWithSessionKey(updatedBlob, restored);
    expect(updated.mnemonics[0].nextIndex).toBe(2);
  });

  it('roundtrips KChat 148-byte .kcb (KCB1 + KCW1) backup and rejects tampered AAD', () => {
    const privHex = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    const backup = encryptKcbBackup(privHex, 'KChatPass99!', 'https://212.74.39.37/', '100001', 'desktop', TEST_ROUNDS);
    expect(backup.length).toBe(148);
    expect(isValidKcbBytes(backup)).toBe(true);

    const expectedScope = kcbScopeId('https://212.74.39.37', '100001', 'desktop');
    const decoded = decryptKcbBackup(backup, 'KChatPass99!', TEST_ROUNDS);
    expect(decoded.privKeyHex).toBe(privHex);
    expect(decoded.scopeHex).toBe(expectedScope);

    // Wrong password fails
    expect(() => decryptKcbBackup(backup, 'WrongPass', TEST_ROUNDS)).toThrow();

    // Tampering with scope_id (AAD) fails Poly1305 authentication
    const tampered = new Uint8Array(backup);
    tampered[10] = tampered[10] === 0x30 ? 0x31 : 0x30;
    expect(() => decryptKcbBackup(tampered, 'KChatPass99!', TEST_ROUNDS)).toThrow();
  });
});
