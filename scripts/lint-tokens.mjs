#!/usr/bin/env node
/**
 * CI Guard (docs/06 & docs/10):
 * Forbids raw #HEX color literals inside UI components so that Light/Dark themes
 * and WCAG 2.1 AA contrast ratios are always governed by design/design-tokens.json.
 */
import fs from 'node:fs';
import path from 'node:path';

const TARGET_DIRS = [
  'apps/mobile/components',
  'apps/admin/src/components',
];

const HEX_REGEX = /#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b/g;
const ALLOWED_EXT = new Set(['.ts', '.tsx', '.js', '.jsx', '.css']);

function walk(dir, files = []) {
  if (!fs.existsSync(dir)) return files;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === 'node_modules' || entry.name === '__tests__') continue;
      walk(full, files);
    } else if (ALLOWED_EXT.has(path.extname(entry.name))) {
      files.push(full);
    }
  }
  return files;
}

const violations = [];
for (const relDir of TARGET_DIRS) {
  const absDir = path.resolve(process.cwd(), relDir);
  for (const file of walk(absDir)) {
    const lines = fs.readFileSync(file, 'utf8').split('\n');
    lines.forEach((line, idx) => {
      // Allow explicit opt-out comment only when unavoidable
      if (line.includes('tokens-lint-ignore')) return;
      const matches = line.match(HEX_REGEX);
      if (matches) {
        violations.push(`${path.relative(process.cwd(), file)}:${idx + 1} -> ${matches.join(', ')}`);
      }
    });
  }
}

if (violations.length > 0) {
  console.error('[FAIL] lint:tokens — Raw #HEX color literals found in UI components (use semantic tokens from design/design-tokens.json):');
  for (const v of violations) console.error('  -', v);
  process.exit(1);
}

console.log('[PASS] lint:tokens — 0 raw #HEX literals in UI components');
