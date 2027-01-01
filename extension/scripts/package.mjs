import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');
const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
const version = pkg.version || '0.2.34';
const distDir = path.join(root, 'dist');

const archives = [
  { target: 'chrome', filename: `kchat-wallet-chrome-v${version}.zip` },
  { target: 'firefox', filename: `kchat-wallet-firefox-v${version}.xpi` },
];

const sums = [];

for (const { target, filename } of archives) {
  const srcDir = path.join(distDir, target);
  if (!fs.existsSync(srcDir)) {
    throw new Error(`Missing build directory ${srcDir}. Run "npm run build:all" first.`);
  }
  const outPath = path.join(distDir, filename);
  fs.rmSync(outPath, { force: true });
  execFileSync('zip', ['-r', '-q', outPath, '.'], { cwd: srcDir });
  const hash = crypto.createHash('sha256').update(fs.readFileSync(outPath)).digest('hex');
  const kb = (fs.statSync(outPath).size / 1024).toFixed(1);
  sums.push(`${hash}  ${filename}`);
  console.log(`[kchat-wallet] packaged ${filename} (${kb} KB)`);
}

fs.writeFileSync(path.join(distDir, 'SHA256SUMS.txt'), sums.join('\n') + '\n');
console.log(`[kchat-wallet] wrote dist/SHA256SUMS.txt`);
