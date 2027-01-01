import * as esbuild from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');
const args = process.argv.slice(2);
const targetIdx = args.indexOf('--target');
const target = targetIdx >= 0 && args[targetIdx + 1] ? args[targetIdx + 1] : 'chrome';
const outDir = path.join(root, 'dist', target);

fs.rmSync(outDir, { recursive: true, force: true });
fs.mkdirSync(path.join(outDir, 'icons'), { recursive: true });

// 1. Build isolated IIFE bundles for inpage & content scripts
await Promise.all([
  esbuild.build({
    entryPoints: [path.join(root, 'src/provider/inpage.ts')],
    outfile: path.join(outDir, 'inpage.js'),
    bundle: true,
    format: 'iife',
    target: 'es2022',
    minify: true,
    sourcemap: false,
  }),
  esbuild.build({
    entryPoints: [path.join(root, 'src/provider/content.ts')],
    outfile: path.join(outDir, 'content.js'),
    bundle: true,
    format: 'iife',
    target: 'es2022',
    minify: true,
    sourcemap: false,
  }),
  esbuild.build({
    entryPoints: [path.join(root, 'src/background/index.ts')],
    outfile: path.join(outDir, 'background.js'),
    bundle: true,
    format: 'esm',
    target: 'es2022',
    minify: true,
    sourcemap: false,
  }),
  esbuild.build({
    entryPoints: [path.join(root, 'src/ui/popup/main.ts')],
    outfile: path.join(outDir, 'popup.js'),
    bundle: true,
    format: 'esm',
    target: 'es2022',
    minify: true,
    sourcemap: false,
  }),
  esbuild.build({
    entryPoints: [path.join(root, 'src/ui/approval/main.ts')],
    outfile: path.join(outDir, 'approval.js'),
    bundle: true,
    format: 'esm',
    target: 'es2022',
    minify: true,
    sourcemap: false,
  }),
]);

// 2. Copy static HTML/CSS/icons
const staticAssets = [
  ['src/ui/popup/popup.html', 'popup.html'],
  ['src/ui/approval/approval.html', 'approval.html'],
  ['src/ui/styles.css', 'styles.css'],
];
for (const [srcRel, dstName] of staticAssets) {
  fs.copyFileSync(path.join(root, srcRel), path.join(outDir, dstName));
}
const iconSrc = path.join(root, 'public/icons');
for (const f of fs.readdirSync(iconSrc)) {
  if (f.endsWith('.png') || f.endsWith('.svg')) {
    fs.copyFileSync(path.join(iconSrc, f), path.join(outDir, 'icons', f));
  }
}

// 3. Emit target-specific manifest.json
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'manifest.json'), 'utf8'));
if (target === 'firefox') {
  manifest.browser_specific_settings = {
    gecko: {
      id: 'wallet@kchat.kense.io',
      strict_min_version: '121.0',
    },
  };
  manifest.background = { scripts: ['background.js'], type: 'module' };
}
fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2));

// Report bundle sizes
const files = fs.readdirSync(outDir).filter((f) => f.endsWith('.js') || f.endsWith('.css'));
let totalBytes = 0;
for (const f of files) {
  const sz = fs.statSync(path.join(outDir, f)).size;
  totalBytes += sz;
}
console.log(`[kchat-wallet] built ${target} -> ${outDir} (${(totalBytes / 1024).toFixed(1)} KB JS/CSS)`);
