/**
 * Markdown is written for GitHub; these two plugins make it work on the site.
 *
 * Both run on the syntax tree, so an alert or a link inside a code block is left
 * alone. They run before Starlight's own plugins, which then style the asides.
 */
import { statSync } from 'node:fs';
import { join, posix } from 'node:path';
import { visit } from 'unist-util-visit';
import { HOME, IMAGE_FILE, REPO_ROOT, SITE_ROOT, loadEntries } from '../../scripts/content-sources.mjs';
import { SECTIONS } from './sections.mjs';

/** GitHub alert -> Starlight aside. A label is set only where the names differ. */
const ALERTS = {
  NOTE: { name: 'note' },
  TIP: { name: 'tip' },
  IMPORTANT: { name: 'note', label: '重要' },
  WARNING: { name: 'caution' },
  CAUTION: { name: 'danger' },
};
const ALERT = /^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(?:\n|$)/;

export function remarkAlerts() {
  return (tree) => {
    visit(tree, 'blockquote', (node, index, parent) => {
      const first = node.children[0];
      const text = first?.type === 'paragraph' ? first.children[0] : undefined;
      const match = text?.type === 'text' ? text.value.match(ALERT) : null;
      if (!match || !parent) return;

      text.value = text.value.slice(match[0].length);
      if (!text.value) first.children.shift();
      const children = first.children.length ? node.children : node.children.slice(1);

      const { name, label } = ALERTS[match[1]];
      if (label) {
        children.unshift({ type: 'paragraph', data: { directiveLabel: true }, children: [{ type: 'text', value: label }] });
      }
      parent.children[index] = { type: 'containerDirective', name, attributes: {}, children };
    });
  };
}

const ABSOLUTE = /^([a-z][a-z0-9+.-]*:|\/\/)/i;

/**
 * Relative links and images, resolved from the file they are written in.
 *
 *   a published file, a script's folder, a
 *   section or a script category                -> its page on the site
 *   an image                                    -> /media/<repo path>
 *   anything else in the repository             -> the file on GitHub
 *
 * A path that is not in the repository fails the build.
 */
export function remarkRepoLinks({ base, repo }) {
  const prefix = base === '/' ? '' : base;

  return (tree, file) => {
    const entries = loadEntries();
    const source = [HOME, ...entries].find((e) => join(SITE_ROOT, e.filePath) === file.path);
    if (!source) return;

    const routes = new Map(SECTIONS.map((s) => [s.dir, `/${s.dir}/`]));
    for (const e of entries) {
      routes.set(e.file, e.route);
      if (e.section !== 'scripts') continue;
      const [category] = e.file.split('/');
      routes.set(posix.dirname(e.file), e.route).set(category, `/scripts/#${category.toLowerCase()}`);
    }

    const resolve = (href, node) => {
      if (!href || href.startsWith('#') || ABSOLUTE.test(href)) return href;
      if (href.startsWith('/')) throw new Error(`[content] ${source.file}: "${href}" — link to the file with a relative path, so it also works on GitHub`);

      const [path, hash] = href.split('#');
      const target = posix.join(posix.dirname(source.file), decodeURI(path)).replace(/\/$/, '');
      const fragment = hash ? `#${hash}` : '';
      const route = routes.get(target);
      if (route) return `${prefix}${route}${fragment}`;

      const stat = target.startsWith('..') ? undefined : statSync(join(REPO_ROOT, target), { throwIfNoEntry: false });
      if (!stat) throw new Error(`[content] ${source.file}: "${href}" does not exist in the repository`);
      if (node.type === 'image' || IMAGE_FILE.test(target)) return encodeURI(`${prefix}/media/${target}`);
      if (!repo.url) return href;
      return encodeURI(`${repo.url}/${stat.isDirectory() ? 'tree' : 'blob'}/${repo.branch}/${target}`) + fragment;
    };

    visit(tree, ['link', 'image', 'definition'], (node) => {
      node.url = resolve(node.url, node);
    });
  };
}
