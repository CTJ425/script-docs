import { defineCollection } from 'astro:content';
import type { Loader } from 'astro/loaders';
import { z } from 'astro/zod';
import { i18nLoader } from '@astrojs/starlight/loaders';
import { docsSchema, i18nSchema } from '@astrojs/starlight/schema';
import { readFileSync } from 'node:fs';
import { join, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseFrontmatter } from '@astrojs/markdown-remark';
import { HOME, REPO_ROOT, SITE_ROOT, loadEntries, repoInfo, siteIdentity } from '../scripts/content-sources.mjs';
import { MARKDOWN_DIRS } from './lib/sections.mjs';

const tags = z.array(z.string().trim().min(1).toLowerCase()).default([]);
const source = z.object({ title: z.string().min(1), url: z.url() });

/** What every SOP and manual must state. Unknown keys fail, so a typo is caught. */
const procedure = z
  .strictObject({
    title: z.string().min(1),
    description: z.string().min(1),
    /** Only the author sets `verified`: it means the steps were run on a real system. */
    status: z.enum(['draft', 'verified', 'deprecated']),
    appliesTo: z.array(z.string().min(1)).min(1),
    /** When the content last changed. */
    updated: z.coerce.date(),
    /** When the steps were last run. */
    verified: z.coerce.date().optional(),
    source: z.array(source).default([]),
    tags,
  })
  .refine((p) => p.status !== 'verified' || p.verified, { path: ['verified'], message: 'required when status is verified' });

const manual = procedure.refine((p) => p.source.length > 0, { path: ['source'], message: 'a manual names the vendor documents it condenses' });

const USAGE = z.enum(['using', 'tried', 'dropped']);

const note = z.strictObject({
  title: z.string().min(1),
  description: z.string().min(1),
  /** First published. */
  date: z.coerce.date().optional(),
  updated: z.coerce.date(),
  tags,
});

/** A note about a tool also says whether the author still uses it. */
const tool = note.extend({ usage: USAGE, url: z.url().optional() });

const schemaFor = (e: { section: string; file: string }) =>
  e.section === 'manuals' ? manual : e.section === 'sops' ? procedure : e.file.startsWith('notes/tools/') ? tool : note;

/**
 * One collection over files that live outside site/, read in place.
 *
 * `lastUpdated` and `editUrl` are set here because Starlight would otherwise
 * derive both from `filePath`, which is virtual (see content-sources.mjs).
 */
const repository: Loader = {
  name: 'repository',
  async load({ store, parseData, renderMarkdown, generateDigest, watcher, logger }) {
    const repo = repoInfo();
    const editUrl = (file: string) => (repo.url ? `${repo.url}/edit/${repo.branch}/${file}` : false);

    const sync = async () => {
      const entries = loadEntries();
      store.clear();

      const add = async (id: string, filePath: string, data: Record<string, unknown>, body: string) =>
        store.set({
          id,
          filePath,
          body,
          data: await parseData({ id, data, filePath }),
          digest: generateDigest({ data, body }),
          rendered: await renderMarkdown(body, { fileURL: pathToFileURL(join(SITE_ROOT, filePath)) }),
        });

      for (const e of entries) {
        let data: Record<string, unknown> = e.frontmatter;
        if (MARKDOWN_DIRS.includes(e.section)) {
          const parsed = schemaFor(e).safeParse(data);
          if (!parsed.success) throw new Error(`[content] ${e.file}: frontmatter\n${z.prettifyError(parsed.error)}`);
          data = parsed.data;
        }
        const { updated, date, ...rest } = data;
        await add(e.id, e.filePath, { ...rest, sidebar: e.sidebar, lastUpdated: updated ? new Date(updated as string) : false, editUrl: editUrl(e.file) }, e.body);
      }

      const { name, tagline } = siteIdentity();
      const home = parseFrontmatter(readFileSync(join(REPO_ROOT, HOME.file), 'utf8'));
      await add(
        'index',
        HOME.filePath,
        { title: name, description: tagline, head: [{ tag: 'title', content: name }], tableOfContents: false, lastUpdated: false, editUrl: editUrl(HOME.file) },
        home.content
      );
      logger.info(`${entries.length + 1} pages from the repository`);
    };

    await sync();

    // In dev, a saved, added or removed markdown file reloads the content.
    const roots = ['pages', ...new Set(loadEntries().map((e) => e.file.split('/')[0]))].map((d) => join(REPO_ROOT, d));
    watcher?.add(roots);
    watcher?.on('all', (_event, path) => {
      if (path.endsWith('.md') && roots.some((r) => path.startsWith(r + sep))) {
        sync().catch((err: Error) => logger.error(err.message));
      }
    });
  },
};

export const collections = {
  /** Interface text that Starlight has no zh-TW wording for. */
  i18n: defineCollection({ loader: i18nLoader(), schema: i18nSchema() }),
  docs: defineCollection({
    loader: repository,
    schema: docsSchema({
      extend: z.object({
        status: z.enum(['draft', 'verified', 'deprecated']).optional(),
        appliesTo: z.array(z.string()).optional(),
        verified: z.date().optional(),
        source: z.array(source).optional(),
        usage: USAGE.optional(),
        url: z.url().optional(),
        tags,
      }),
    }),
  }),
};
