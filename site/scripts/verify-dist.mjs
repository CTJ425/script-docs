/**
 * Reads the built site, not the source, and asserts on what a visitor gets: a
 * route that was never produced, a link that goes nowhere, a page with no title
 * or description, a command that is not what the file says, a search index that
 * missed a page.
 *
 *   npm run build && node scripts/verify-dist.mjs
 */
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join, posix } from 'node:path';
import { SECTIONS } from '../src/lib/sections.mjs';
import { SITE_ROOT, deployment, fences, loadEntries, siteIdentity } from './content-sources.mjs';

const DIST = join(SITE_ROOT, 'dist');
const { site, base } = deployment();
const prefix = base === '/' ? '' : base;
const { name } = siteIdentity();

if (!existsSync(DIST)) {
  console.error('dist/ does not exist — run `npm run build` first.');
  process.exit(1);
}

let failures = 0;
const check = (label, pass, detail = '') => {
  if (!pass) failures++;
  console.log(`  ${pass ? 'ok  ' : 'FAIL'} ${label}${detail ? ` — ${detail}` : ''}`);
};

/* ----------------------------------------------------------------- helpers */

const ENTITY = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'", nbsp: '\u00a0' };
const decode = (s) =>
  s
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)))
    .replace(/&([a-z]+);/gi, (m, n) => ENTITY[n.toLowerCase()] ?? m);

const stripTags = (s) => s.replace(/<[^>]+>/g, '');

function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
    e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)]
  );
}

const pages = new Map(); // route -> html
for (const file of walk(DIST).filter((f) => f.endsWith('.html'))) {
  const rel = posix.relative(DIST.split('\\').join('/'), file.split('\\').join('/'));
  if (rel.startsWith('pagefind/')) continue;
  const route = rel === 'index.html' ? '/' : rel === '404.html' ? '/404/' : `/${rel.replace(/index\.html$/, '')}`;
  pages.set(route, readFileSync(file, 'utf8'));
}

const attr = (html, re) => html.match(re)?.[1];

const entries = loadEntries();
const sections = SECTIONS.filter((s) => entries.some((e) => e.section === s.dir));
const expected = ['/', '/404/', ...sections.map((s) => `/${s.dir}/`), ...entries.map((e) => e.route)];

console.log('\n=== every route exists');
{
  const missing = expected.filter((r) => !pages.has(r));
  check(`${expected.length} expected routes are built`, missing.length === 0, missing.join(', '));
  const extra = [...pages.keys()].filter((r) => !expected.includes(r));
  check('and no others', extra.length === 0, extra.join(', '));
}

console.log('\n=== old URLs still lead somewhere');
for (const line of readFileSync(join(DIST, '_redirects'), 'utf8').split('\n').filter((l) => l && !l.startsWith('#'))) {
  const [from, to, code] = line.split(/\s+/);
  const [path, hash] = to.split('#');
  const target = pages.get(path);
  check(`${from} -> ${to}`, code === '301' && !pages.has(from) && !!target && (!hash || target.includes(` id="${hash}"`)));
}

console.log('\n=== every page can be found, shared and read');
for (const [route, html] of [...pages].sort()) {
  const title = attr(html, /<title>([^<]*)<\/title>/);
  const problems = [];
  if (!title) problems.push('no <title>');
  else if (route === '/' ? title !== name : !title.endsWith(`| ${name}`)) problems.push(`title does not carry the site name: ${title}`);
  if (!attr(html, /<meta name="description" content="([^"]+)"/)) problems.push('no meta description');
  if (!attr(html, /<link rel="canonical" href="([^"]+)"/)) problems.push('no canonical');
  if (!attr(html, /<meta property="og:title" content="([^"]+)"/)) problems.push('no og:title');
  if (!/<html lang="zh-TW"/.test(html)) problems.push('lang is not zh-TW');
  const h1 = (html.match(/<h1[\s>]/g) ?? []).length;
  if (h1 !== 1) problems.push(`${h1} <h1> (want 1)`);
  if (/>undefined<|\[object Object\]|>NaN</.test(html)) problems.push('renders undefined / [object Object] / NaN');
  if (/<p>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]/.test(html)) problems.push('an alert was not converted');
  check(route, problems.length === 0, problems.join('; '));
}

console.log('\n=== links go somewhere');
{
  const ids = new Map([...pages].map(([r, h]) => [r, new Set([...h.matchAll(/\sid="([^"]+)"/g)].map((m) => decode(m[1])))]));
  const dead = [];
  let count = 0;

  for (const [route, html] of pages) {
    for (const m of html.matchAll(/<a\s[^>]*?href="([^"]+)"/g)) {
      const href = decode(m[1]);
      if (/^(https?:|mailto:|\/\/)/.test(href)) continue;
      count++;

      let path;
      let hash = '';
      if (href.startsWith('#')) {
        path = route;
        hash = href.slice(1);
      } else {
        const [p, h = ''] = href.split('#');
        hash = h;
        if (!p.startsWith(`${prefix}/`) && p !== prefix) {
          dead.push(`${route} -> ${href} (outside the deploy base "${prefix}")`);
          continue;
        }
        path = decodeURI(p.slice(prefix.length) || '/');
      }

      const isFile = /\.[a-z0-9]+$/i.test(path);
      const exists = isFile ? existsSync(join(DIST, path)) : pages.has(path.endsWith('/') ? path : `${path}/`);
      if (!exists) {
        dead.push(`${route} -> ${href}`);
        continue;
      }
      if (hash && !isFile && !ids.get(path.endsWith('/') ? path : `${path}/`)?.has(decodeURIComponent(hash))) {
        dead.push(`${route} -> ${href} (no such anchor)`);
      }
    }
  }
  check(`${count} internal links all resolve (incl. anchors), under base "${prefix || '/'}"`, dead.length === 0, dead.slice(0, 6).join('; '));

  // An image written relative to a page must have been copied to /media/.
  const missing = [];
  let images = 0;
  for (const [route, html] of pages) {
    for (const m of html.matchAll(/<img\s[^>]*?src="([^"]+)"/g)) {
      const src = decode(m[1]);
      if (/^(https?:|data:|\/\/)/.test(src)) continue;
      images++;
      if (!src.startsWith(`${prefix}/`) || !existsSync(join(DIST, decodeURI(src.slice(prefix.length))))) {
        missing.push(`${route} -> ${src}`);
      }
    }
  }
  check(`${images} internal images all exist in dist`, missing.length === 0, missing.slice(0, 6).join('; '));
}

console.log('\n=== a command is exactly what the file says');
for (const e of entries) {
  const html = pages.get(e.route);
  if (!html) continue;
  // The copy button carries the text it copies, with newlines as U+007F.
  const got = [...html.matchAll(/<button[^>]*\sdata-code="([^"]*)"/g)].map((m) => decode(m[1]).replaceAll('\u007f', '\n'));
  const want = fences(e.body).map((f) => f.code);
  const bad = want.findIndex((code, i) => code !== got[i]);
  check(
    `${e.route}  (${want.length} blocks)`,
    want.length === got.length && bad === -1,
    want.length !== got.length ? `${got.length} on the page` : bad === -1 ? '' : `block ${bad + 1}: ${JSON.stringify(got[bad].slice(0, 60))}`
  );
}

console.log('\n=== SOPs, manuals and tool notes state their status');
for (const e of entries.filter((e) => e.frontmatter.usage)) {
  check(e.route, pages.get(e.route)?.includes(`data-usage="${e.frontmatter.usage}"`), e.frontmatter.usage);
}
for (const e of entries.filter((e) => e.frontmatter.status)) {
  check(e.route, pages.get(e.route)?.includes(`data-status="${e.frontmatter.status}"`), e.frontmatter.status);
}

console.log('\n=== every SOP can be marked step by step');
for (const e of entries.filter((e) => e.section === 'sops')) {
  const html = pages.get(e.route) ?? '';
  const names = (attr) => [...html.matchAll(new RegExp(`\\s${attr}="(\\d+)"`, 'g'))].map((m) => m[1]).join();
  const steps = names('data-step');
  const ok = steps.split(',').length >= 3 && steps === names('data-marks');
  check(`${e.route}  (${steps})`, ok, ok ? '' : 'a step without a button, or no steps found');
}

console.log('\n=== sitemap, robots and search');
{
  const file = (f) => (existsSync(join(DIST, f)) ? readFileSync(join(DIST, f), 'utf8') : '');
  const urls = [...file('sitemap-0.xml').matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1]);
  const missing = expected.filter((r) => r !== '/404/' && !urls.includes(`${site}${prefix}${r}`));
  check('the sitemap lists every page', missing.length === 0, missing.slice(0, 5).join(', '));
  check('robots.txt points at the sitemap', file('robots.txt').includes(`Sitemap: ${site}${prefix}/sitemap-index.xml`));

  const index = file('pagefind/pagefind-entry.json');
  const indexed = index ? Object.values(JSON.parse(index).languages).reduce((n, l) => n + l.page_count, 0) : 0;
  const bodies = [...pages.values()].filter((h) => h.includes('data-pagefind-body')).length;
  // Section lists are left out: they would outrank the pages they list.
  check(`the home page and every entry are in the search index (${indexed})`, bodies === entries.length + 1 && indexed === bodies);
}

console.log(failures ? `\n${failures} FAILURE(S)` : '\nall dist checks passed');
process.exit(failures ? 1 : 0);
