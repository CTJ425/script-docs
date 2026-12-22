/**
 * What must be true of the repository before the site is built.
 *
 * The build itself rejects malformed frontmatter, a file at the wrong depth and
 * a link to nothing; this adds the writing rules that would otherwise only show
 * up as a page that is subtly wrong.
 *
 *   node scripts/verify-content.mjs
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { REPO_ROOT, REVISION_LINE, fences, loadMarkdownSources, loadScriptSources, siteIdentity } from './content-sources.mjs';

let failures = 0;
const check = (label, pass, detail = '') => {
  if (!pass) failures++;
  console.log(`  ${pass ? 'ok  ' : 'FAIL'} ${label}${detail ? ` — ${detail}` : ''}`);
};
const warn = (label) => console.log(`  warn ${label}`);

const read = (rel) => readFileSync(join(REPO_ROOT, rel), 'utf8');
const today = new Date();

console.log('\n=== the product has one name');
{
  const { name, tagline } = siteIdentity();
  check('the root README names the product (its H1)', name.length > 0 && name !== 'site', JSON.stringify(name));
  check('the root README opens with a tagline', tagline.length > 0, JSON.stringify(tagline));
  check('the root README carries a revision date', REVISION_LINE.test(read('README.md')));
}

console.log('\n=== the rules files are one file');
{
  const [a, b, c] = ['CLAUDE.md', '.cursorrules', '.windsurfrules'].map(read);
  check('CLAUDE.md, .cursorrules and .windsurfrules are byte-identical', a === b && b === c);
}

console.log('\n=== scripts');
{
  const scripts = loadScriptSources();
  check('at least one script is published', scripts.length > 0, `${scripts.length}`);
  for (const s of scripts) {
    const [h1, ...rest] = s.body.split('\n');
    check(`${s.file}: starts with an H1`, /^#\s+\S/.test(h1));
    const next = rest.find((l) => l.trim() !== '');
    check(`${s.file}: a "> 最後更新：YYYY-MM-DD" line sits under the H1`, next !== undefined && REVISION_LINE.test(next));
    if (s.updated) check(`${s.file}: the revision date is not in the future`, new Date(s.updated) <= today, s.updated);
  }
}

/** The H2s a page must have, in order. Others may only follow the last of them. */
const TEMPLATE = {
  sops: ['適用範圍', '事前準備', '執行步驟', '驗證', '復原'],
  manuals: ['適用版本', /^(安裝|維護)$/, '常見問題', '原廠文件'],
};
const SHELL = /^(bash|sh|shell|zsh|powershell|ps1)$/;
const PRIVATE_IP = /\b(10\.\d+|172\.(1[6-9]|2\d|3[01])|192\.168)\.\d+\.\d+\b/;

console.log('\n=== SOPs, manuals and notes');
for (const p of loadMarkdownSources()) {
  const src = read(p.file);
  const prose = p.body.replace(/^(`{3,}|~{3,})[\s\S]*?^\1\s*$/gm, '');
  check(`${p.file}: the body has no H1 (the title is in the frontmatter)`, !/^#\s+\S/m.test(prose));

  const h2 = [...prose.matchAll(/^##\s+(.+?)\s*$/gm)].map((m) => m[1]);
  const want = TEMPLATE[p.section];
  // A manual may have both 安裝 and 維護, which count as one place in the order.
  const got = p.section === 'manuals' ? h2.filter((h, i) => !(h === '維護' && h2[i - 1] === '安裝')) : h2;
  if (want) {
    check(
      `${p.file}: has the template's H2 headings, in order`,
      want.every((w, i) => (w instanceof RegExp ? w.test(got[i] ?? '') : w === got[i])),
      h2.join(' / ')
    );
  }

  for (const f of fences(p.body).filter((b) => SHELL.test(b.lang))) {
    const bad = f.code.split('\n').find((l) => /^(\$|PS [^>]*>)\s/.test(l));
    if (bad) check(`${p.file}: a command has no shell prompt`, false, bad);
  }
  check(`${p.file}: uses GitHub alerts, not ":::"`, !/^:::/m.test(prose));
  check(`${p.file}: names no home directory`, !/\/home\/(?!<)[a-z]/.test(src), src.match(/\/home\/\S+/)?.[0]);

  const { updated, verified } = p.frontmatter;
  for (const [key, value] of Object.entries({ updated, verified })) {
    if (value) check(`${p.file}: ${key} is not in the future`, new Date(value) <= today);
  }
  const ip = src.match(PRIVATE_IP)?.[0];
  if (ip) warn(`${p.file}: private address ${ip} — use 192.0.2.0/24 unless the example needs it`);
}

console.log(failures ? `\n${failures} FAILURE(S)` : '\nall content checks passed');
process.exit(failures ? 1 : 0);
