import { bytesToHex, hexToBytes, utf8ToBytes } from '@noble/hashes/utils';
import { evmAddressFromPrivKey, personalSign } from '../extension/src/core/keyring';
import {
  decryptKcbBackup,
  decryptVaultWithPassword,
  encryptKcbBackup,
  encryptVault,
  isValidKcbBytes,
  randomBytes,
  zeroize,
} from '../extension/src/core/vault';
import { renderQrSvg } from '../extension/src/ui/qr';

(window as unknown as Record<string, unknown>).KChatCrypto = {
  renderQrSvg,
  generatePrivKeyHex(): string {
    const b = randomBytes(32);
    try {
      return bytesToHex(b);
    } finally {
      zeroize(b);
    }
  },
  addressFromPrivKeyHex(privHex: string): string {
    const clean = privHex.trim().replace(/^0x/i, '');
    if (!/^[0-9a-fA-F]{64}$/.test(clean)) throw new Error('私钥格式无效（需 64 位十六进制）');
    const b = hexToBytes(clean);
    try {
      return evmAddressFromPrivKey(b);
    } finally {
      zeroize(b);
    }
  },
  signMessage(privHex: string, message: string): string {
    const b = hexToBytes(privHex.trim().replace(/^0x/i, ''));
    try {
      return personalSign(b, utf8ToBytes(message));
    } finally {
      zeroize(b);
    }
  },
  isValidKcbBytes,
  decryptKcbBackup,
  encryptKcbBackup,
  async encryptLocalKey(privKeyHex: string, password: string) {
    const { blob } = await encryptVault(
      { mnemonics: [], importedKeys: [{ id: 'local', name: 'KChat', source: 'kcb', privKeyHex }] },
      password,
    );
    return blob;
  },
  async decryptLocalKey(blob: Parameters<typeof decryptVaultWithPassword>[0], password: string): Promise<string> {
    const { payload } = await decryptVaultWithPassword(blob, password);
    const k = payload.importedKeys[0]?.privKeyHex;
    if (!k) throw new Error('本地钱包数据损坏');
    return k;
  },
};
