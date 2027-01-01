// Minimal offline ISO/IEC 18004 QR Code SVG generator (Byte mode, ECC Level L, Version 3 & 4)
// Supports up to 78 ASCII/UTF-8 bytes (covers all EVM/TRON/BTC/SOL wallet addresses).

const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
(() => {
  let x = 1;
  for (let i = 0; i < 255; i++) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) GF_EXP[i] = GF_EXP[i - 255];
})();

function gfMul(a: number, b: number): number {
  return a === 0 || b === 0 ? 0 : GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

function rsGenerator(degree: number): Uint8Array {
  let poly = new Uint8Array([1]);
  for (let i = 0; i < degree; i++) {
    const next = new Uint8Array(poly.length + 1);
    const root = GF_EXP[i];
    for (let j = 0; j < poly.length; j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], root);
    }
    poly = next;
  }
  return poly;
}

function rsComputeEcc(data: Uint8Array, eccLen: number): Uint8Array {
  const gen = rsGenerator(eccLen);
  const res = new Uint8Array(eccLen);
  for (const b of data) {
    const factor = b ^ res[0];
    res.copyWithin(0, 1);
    res[eccLen - 1] = 0;
    for (let j = 0; j < eccLen; j++) {
      res[j] ^= gfMul(gen[j + 1], factor);
    }
  }
  return res;
}

interface QrSpec {
  version: number;
  size: number;
  dataCodewords: number;
  eccCodewords: number;
  alignPos: number;
}

const SPECS: QrSpec[] = [
  { version: 3, size: 29, dataCodewords: 55, eccCodewords: 15, alignPos: 22 },
  { version: 4, size: 33, dataCodewords: 80, eccCodewords: 20, alignPos: 26 },
  { version: 5, size: 37, dataCodewords: 108, eccCodewords: 26, alignPos: 30 },
];

// Format info for ECC Level L (01) and mask 0 (000) -> 15-bit BCH(15,5) XOR 0x5412 = 0x77c4
const FORMAT_BITS_L_MASK0 = 0x77c4;

export function generateQrMatrix(text: string): boolean[][] {
  const bytes = new TextEncoder().encode(text);
  const spec = bytes.length <= 53 ? SPECS[0] : bytes.length <= 78 ? SPECS[1] : SPECS[2];
  if (bytes.length > spec.dataCodewords - 2) {
    throw new Error('QR payload exceeds 106 bytes');
  }

  // 1. Build bit stream: mode (0100) + len (8 bits) + data + terminator + padding
  const bits: number[] = [];
  const pushBits = (val: number, len: number) => {
    for (let i = len - 1; i >= 0; i--) bits.push((val >> i) & 1);
  };
  pushBits(0b0100, 4);
  pushBits(bytes.length, 8);
  for (const b of bytes) pushBits(b, 8);
  const maxBits = spec.dataCodewords * 8;
  pushBits(0, Math.min(4, maxBits - bits.length));
  while (bits.length % 8 !== 0) bits.push(0);

  const data = new Uint8Array(spec.dataCodewords);
  for (let i = 0; i < bits.length / 8; i++) {
    let v = 0;
    for (let j = 0; j < 8; j++) v = (v << 1) | bits[i * 8 + j];
    data[i] = v;
  }
  const pads = [0xec, 0x11];
  for (let i = bits.length / 8, p = 0; i < spec.dataCodewords; i++, p ^= 1) {
    data[i] = pads[p];
  }

  const ecc = rsComputeEcc(data, spec.eccCodewords);
  const allCodewords = new Uint8Array(data.length + ecc.length);
  allCodewords.set(data, 0);
  allCodewords.set(ecc, data.length);

  // 2. Initialize matrix
  const n = spec.size;
  const grid: boolean[][] = Array.from({ length: n }, () => Array<boolean>(n).fill(false));
  const reserved: boolean[][] = Array.from({ length: n }, () => Array<boolean>(n).fill(false));

  const setMod = (r: number, c: number, dark: boolean) => {
    if (r < 0 || c < 0 || r >= n || c >= n) return;
    grid[r][c] = dark;
    reserved[r][c] = true;
  };

  const drawFinder = (r0: number, c0: number) => {
    for (let dr = -1; dr <= 7; dr++) {
      for (let dc = -1; dc <= 7; dc++) {
        const r = r0 + dr;
        const c = c0 + dc;
        if (r < 0 || c < 0 || r >= n || c >= n) continue;
        const inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
        const dark =
          inOuter && (dr === 0 || dr === 6 || dc === 0 || dc === 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
        setMod(r, c, dark);
      }
    }
  };

  drawFinder(0, 0);
  drawFinder(0, n - 7);
  drawFinder(n - 7, 0);

  // Alignment pattern
  const ap = spec.alignPos;
  for (let dr = -2; dr <= 2; dr++) {
    for (let dc = -2; dc <= 2; dc++) {
      const dark = Math.max(Math.abs(dr), Math.abs(dc)) !== 1;
      setMod(ap + dr, ap + dc, dark);
    }
  }

  // Timing patterns
  for (let i = 8; i < n - 8; i++) {
    setMod(6, i, i % 2 === 0);
    setMod(i, 6, i % 2 === 0);
  }

  // Dark module & format info (mask 0)
  setMod(n - 8, 8, true);
  for (let i = 0; i < 15; i++) {
    const bit = ((FORMAT_BITS_L_MASK0 >> i) & 1) === 1;
    // Top-left horizontal/vertical
    if (i < 6) setMod(8, i, bit);
    else if (i === 6) setMod(8, 7, bit);
    else if (i === 7) setMod(8, 8, bit);
    else if (i === 8) setMod(7, 8, bit);
    else setMod(14 - i, 8, bit);

    // Split copies
    if (i < 8) setMod(8, n - 1 - i, bit);
    else setMod(n - 15 + i, 8, bit);
  }

  // 3. Place data bits in zigzag order with mask 0: (r + c) % 2 === 0
  let bitIdx = 0;
  let upward = true;
  for (let right = n - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < n; vert++) {
      const r = upward ? n - 1 - vert : vert;
      for (let j = 0; j < 2; j++) {
        const c = right - j;
        if (reserved[r][c]) continue;
        let dark = false;
        if (bitIdx < allCodewords.length * 8) {
          const byte = allCodewords[bitIdx >> 3];
          dark = ((byte >> (7 - (bitIdx & 7))) & 1) === 1;
          bitIdx++;
        }
        grid[r][c] = (r + c) % 2 === 0 ? !dark : dark;
      }
    }
    upward = !upward;
  }

  return grid;
}

export function renderQrSvg(text: string, sizePx = 156): string {
  const mat = generateQrMatrix(text);
  const n = mat.length;
  const quiet = 2;
  const total = n + quiet * 2;
  let paths = '';
  for (let r = 0; r < n; r++) {
    for (let c = 0; c < n; c++) {
      if (mat[r][c]) {
        paths += `M${c + quiet},${r + quiet}h1v1h-1z`;
      }
    }
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${sizePx}" height="${sizePx}" viewBox="0 0 ${total} ${total}" shape-rendering="crispEdges"><rect width="${total}" height="${total}" fill="#ffffff" rx="2"/><path d="${paths}" fill="#111827"/></svg>`;
}
