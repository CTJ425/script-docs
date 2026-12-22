import { unified } from '@astrojs/markdown-remark';
import starlight from '@astrojs/starlight';
import { defineConfig } from 'astro/config';
import { cpSync, existsSync, readFileSync, statSync } from 'node:fs';
import { extname, join, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import { IMAGE_FILE, REPO_ROOT, deployment, loadEntries, mediaDirs, siteIdentity } from './scripts/content-sources.mjs';
import { remarkAlerts, remarkRepoLinks } from './src/lib/remark-repo.mjs';
import { SECTIONS } from './src/lib/sections.mjs';

/**
 * Where the site is served from is decided by the environment, not by this
 * file: SITE_URL / BASE_PATH win, and without them (Cloudflare Pages, local) the
 * site sits at the root. Moving hosts is therefore a setting, not an edit.
 */
const { site, base, repo } = deployment();
const { name, tagline } = siteIdentity();
const published = new Set(loadEntries().map((e) => e.section));

const IMAGE_TYPES = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.avif': 'image/avif',
  '.svg': 'image/svg+xml',
};

/**
 * Images live beside the writing (an img/ folder, or a script's own folder)
 * so GitHub shows them; the site serves the same files under /media/<repo path>.
 * In dev they are read from the repo; a build copies the images, and only the
 * images, into dist.
 */
const media = {
  name: 'repo-media',
  hooks: {
    'astro:server:setup': ({ server }) => {
      const prefix = `${base === '/' ? '' : base}/media/`;
      server.middlewares.use((req, res, next) => {
        const path = decodeURI((req.url ?? '').split('?')[0]);
        if (!path.startsWith(prefix)) return next();
        const rel = posix.normalize(path.slice(prefix.length));
        const file = join(REPO_ROOT, rel);
        const type = IMAGE_TYPES[extname(rel).toLowerCase()];
        if (!type || !mediaDirs().some((d) => rel.startsWith(`${d}/`)) || !existsSync(file) || !statSync(file).isFile()) {
          return next();
        }
        res.setHeader('Content-Type', type);
        res.end(readFileSync(file));
      });
    },
    'astro:build:done': ({ dir }) => {
      for (const d of mediaDirs()) {
        const from = join(REPO_ROOT, d);
        if (!existsSync(from)) continue;
        cpSync(from, join(fileURLToPath(dir), 'media', d), {
          recursive: true,
          filter: (src) => statSync(src).isDirectory() ? !/[/\\](node_modules|\.[^/\\]+)$/.test(src) : IMAGE_FILE.test(src),
        });
      }
    },
  },
};

export default defineConfig({
  site,
  base,
  // Every page is a directory with an index.html: it works unchanged on any static
  // host, and a trailing slash is the canonical form.
  trailingSlash: 'always',
  build: { format: 'directory' },
  markdown: { processor: unified({ remarkPlugins: [remarkAlerts, [remarkRepoLinks, { base, repo }]] }) },
  integrations: [
    starlight({
      title: name,
      description: tagline,
      favicon: '/favicon.svg',
      locales: { root: { label: '繁體中文', lang: 'zh-TW' } },
      lastUpdated: true,
      social: repo.url ? [{ icon: 'github', label: 'GitHub', href: repo.url }] : [],
      sidebar: SECTIONS.filter((s) => published.has(s.dir)).map(({ dir, label }) => ({
        label,
        items: [{ autogenerate: { directory: dir } }],
      })),
      components: { PageTitle: './src/components/PageTitle.astro' },
      customCss: ['./src/styles/theme.css'],
      expressiveCode: {
        // A block shows and copies exactly what the file says.
        frames: { extractFileNameFromCode: false, removeCommentsWhenCopyingTerminalFrames: false },
        tabWidth: 0,
        shiki: { langAlias: { cron: 'bash' } },
      },
    }),
    media,
  ],
  devToolbar: { enabled: false },
  // The content lives above site/, in the repo.
  vite: { server: { fs: { allow: ['..'] } } },
});
