import { unified } from '@astrojs/markdown-remark';
import starlight from '@astrojs/starlight';
import { defineConfig } from 'astro/config';
import { cpSync, existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { extname, join, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import { IMAGE_FILE, REPO_ROOT, deployment, loadEntries, mediaDirs, siteIdentity } from './scripts/content-sources.mjs';
import { remarkAlerts, remarkRepoLinks } from './src/lib/remark-repo.mjs';
import { RASTER, toWebp, webpOf } from './src/lib/images.mjs';
import { rehypeWiki } from './src/lib/rehype-wiki.mjs';
import { SECTIONS, groupLabel, placeOf } from './src/lib/sections.mjs';

/**
 * Where the site is served from is decided by the environment, not by this
 * file: SITE_URL / BASE_PATH win, and without them (Cloudflare Pages, local) the
 * site sits at the root. Moving hosts is therefore a setting, not an edit.
 */
const { site, base, repo } = deployment();
const { name, tagline } = siteIdentity();
const entries = loadEntries();

/** One sidebar group per folder; pages directly under a section come first. */
const sidebar = SECTIONS.flatMap(({ dir, label }) => {
  const own = entries.filter((e) => e.section === dir);
  const groups = [...new Set(own.map((e) => placeOf(e.filePath).group))].sort((a, b) => a.localeCompare(b));
  if (!own.length) return [];
  return {
    label,
    items: groups.flatMap((group) =>
      group
        ? { label: groupLabel(group), items: [{ autogenerate: { directory: `${dir}/${group}` } }] }
        : own.filter((e) => !placeOf(e.filePath).group).map((e) => ({ slug: e.id }))
    ),
  };
});

/** The language, shown in the bar of every code block. */
const languageBar = {
  name: 'language-bar',
  hooks: {
    preprocessMetadata: ({ codeBlock }) => {
      codeBlock.props.frame = 'terminal';
      codeBlock.props.title ??= !codeBlock.language || codeBlock.language === 'plaintext' ? 'text' : codeBlock.language;
    },
  },
};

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
 * images, into dist, with a WebP copy of each screenshot.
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
        const original = rel.replace(/\.webp$/i, '');
        if (rel !== original && RASTER.test(original) && mediaDirs().some((d) => rel.startsWith(`${d}/`)) && existsSync(join(REPO_ROOT, original))) {
          toWebp(join(REPO_ROOT, original)).then((data) => res.setHeader('Content-Type', 'image/webp').end(data), next);
          return;
        }
        const file = join(REPO_ROOT, rel);
        const type = IMAGE_TYPES[extname(rel).toLowerCase()];
        if (!type || !mediaDirs().some((d) => rel.startsWith(`${d}/`)) || !existsSync(file) || !statSync(file).isFile()) {
          return next();
        }
        res.setHeader('Content-Type', type);
        res.end(readFileSync(file));
      });
    },
    'astro:build:done': async ({ dir }) => {
      const out = join(fileURLToPath(dir), 'media');
      for (const d of mediaDirs()) {
        const from = join(REPO_ROOT, d);
        if (!existsSync(from)) continue;
        cpSync(from, join(out, d), {
          recursive: true,
          filter: (src) => statSync(src).isDirectory() ? !/[/\\](node_modules|\.[^/\\]+)$/.test(src) : IMAGE_FILE.test(src),
        });
      }
      if (!existsSync(out)) return;
      for (const f of readdirSync(out, { recursive: true }).filter((f) => RASTER.test(f))) {
        writeFileSync(webpOf(join(out, f)), await toWebp(join(out, f)));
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
  markdown: { processor: unified({ remarkPlugins: [remarkAlerts, [remarkRepoLinks, { base, repo }]], rehypePlugins: [rehypeWiki] }) },
  integrations: [
    starlight({
      title: name,
      description: tagline,
      favicon: '/favicon.svg',
      locales: { root: { label: '繁體中文', lang: 'zh-TW' } },
      lastUpdated: true,
      social: repo.url ? [{ icon: 'github', label: 'GitHub', href: repo.url }] : [],
      sidebar,
      head: [{ tag: 'meta', attrs: { name: 'theme-color', content: '#f26a1b' } }],
      components: {
        PageTitle: './src/components/PageTitle.astro',
        TwoColumnContent: './src/components/TwoColumnContent.astro',
        MarkdownContent: './src/components/MarkdownContent.astro',
        ThemeSelect: './src/components/ThemeSelect.astro',
      },
      customCss: ['@fontsource-variable/archivo/wght.css', '@fontsource/ibm-plex-mono/400.css', './src/styles/theme.css'],
      expressiveCode: {
        // A block shows and copies exactly what the file says.
        frames: { extractFileNameFromCode: false, removeCommentsWhenCopyingTerminalFrames: false },
        tabWidth: 0,
        plugins: [languageBar],
        styleOverrides: { borderRadius: '0', borderWidth: '0', frames: { frameBoxShadowCssValue: 'none', terminalTitlebarDotsOpacity: '0' } },
        shiki: { langAlias: { cron: 'bash' } },
      },
    }),
    media,
  ],
  devToolbar: { enabled: false },
  // The content lives above site/, in the repo.
  vite: { server: { fs: { allow: ['..'] } } },
});
