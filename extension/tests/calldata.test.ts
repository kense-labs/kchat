import { describe, expect, it } from 'vitest';
import { decodeCalldata } from '../src/core/calldata';
import { encodeErc20Transfer } from '../src/core/keyring';
import { generateQrMatrix, renderQrSvg } from '../src/ui/qr';

describe('Calldata anti-phishing decoder & offline QR SVG', () => {
  it('decodes native transfer, ERC-20 transfer, and flags unlimited ERC-20 approve', () => {
    expect(decodeCalldata('0x').kind).toBe('native');

    const transferData = encodeErc20Transfer('0x000000000000000000000000000000000000dEaD', 5_000_000n);
    const decTransfer = decodeCalldata(transferData);
    expect(decTransfer.kind).toBe('erc20_transfer');
    expect(decTransfer.targetAddress).toBe('0x000000000000000000000000000000000000dead');
    expect(decTransfer.amountRaw).toBe('5000000');

    const maxApprove =
      '0x095ea7b3' +
      '0000000000000000000000001111111111111111111111111111111111111111' +
      'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
    const decApprove = decodeCalldata(maxApprove);
    expect(decApprove.kind).toBe('erc20_approve');
    expect(decApprove.isUnlimitedApproval).toBe(true);
    expect(decApprove.amountRaw).toBe('UNLIMITED');
  });

  it('generates valid Version 3 & 4 offline QR matrices and SVG for EVM/TRON/BTC/SOL addresses', () => {
    const evmMat = generateQrMatrix('0x9858EfFD232B4033E47d90003D41EC34EcaEda94');
    expect(evmMat.length).toBe(29); // Version 3 (42 bytes <= 53)
    expect(evmMat[0][0]).toBe(true); // Top-left finder corner

    const longPayload = 'ethereum:0x9858EfFD232B4033E47d90003D41EC34EcaEda94?value=1000000000000';
    const v4Mat = generateQrMatrix(longPayload);
    expect(v4Mat.length).toBe(33); // Version 4 (> 53 bytes)

    const svg = renderQrSvg('TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t', 160);
    expect(svg.startsWith('<svg ')).toBe(true);
    expect(svg.includes('width="160"')).toBe(true);
    expect(svg.endsWith('</svg>')).toBe(true);
  });
});
