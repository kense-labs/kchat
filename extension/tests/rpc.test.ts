import { describe, expect, it } from 'vitest';
import { computeUsdCents, formatUnits, formatUsdCents, parseUnits } from '../src/core/prices';
import { decodeAggregate3Uint256, encodeAggregate3 } from '../src/core/rpc';

describe('Prices & Multicall3 encoding', () => {
  it('formats and parses token units without floating-point drift', () => {
    expect(formatUnits(0n, 6)).toBe('0.00');
    expect(formatUnits(0n, 18)).toBe('0.0000');
    expect(formatUnits(12_345_678n, 6, 2)).toBe('12.34');
    expect(formatUnits(1_500_000_000_000_000_000n, 18, 4)).toBe('1.5000');
    expect(parseUnits('12.5', 6)).toBe(12_500_000n);
    expect(parseUnits('0.01', 18)).toBe(10_000_000_000_000_000n);
    expect(() => parseUnits('1.1234567', 6)).toThrow();
  });

  it('computes exact USD cents and formats currency string', () => {
    // 100.50 USDT @ $1.00 = $100.50
    expect(computeUsdCents(100_500_000n, 6, 1_000_000)).toBe(10050);
    expect(formatUsdCents(10050)).toBe('$100.50');
    // 0.5 ETH @ $3,000.00 = $1,500.00
    expect(computeUsdCents(500_000_000_000_000_000n, 18, 3_000_000_000)).toBe(150000);
    expect(formatUsdCents(150000)).toBe('$1,500.00');
  });

  it('encodes Multicall3 aggregate3 and decodes return tuples', () => {
    const encoded = encodeAggregate3([
      { target: '0xcA11bde05977b3631167028862bE2a173976CA11', callData: '0x4d2301cc' + '0'.repeat(64) },
    ]);
    expect(encoded.startsWith('0x82ad56cb')).toBe(true);

    // Construct a mock ABI-encoded Result[] with 2 entries: (true, 0x05) and (false, 0x)
    const w = (hex: string) => hex.padStart(64, '0');
    const tuple0 = w('1') + w('40') + w('20') + w('5');
    const tuple1 = w('0') + w('40') + w('0');
    const off0 = w('40'); // 2 * 32 = 64 bytes after count
    const off1 = w((64 + tuple0.length / 2).toString(16));
    const mockResult = '0x' + w('20') + w('2') + off0 + off1 + tuple0 + tuple1;

    const decoded = decodeAggregate3Uint256(mockResult);
    expect(decoded).toEqual([5n, 0n]);
  });
});
