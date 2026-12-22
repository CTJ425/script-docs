/**
 * Page structure that plain markdown cannot express but the design needs:
 *
 *   an image alone in a paragraph     -> a numbered figure that can be enlarged
 *   a step with one image and no code -> text and image side by side when wide
 *   a list of "**label**：text"       -> aligned rows
 *   a step of a procedure             -> a button to mark it done (StepProgress.astro)
 *
 * A README's "> 最後更新：…" line is dropped: the strip under the title shows it.
 */
import { join } from 'node:path';
import { visit } from 'unist-util-visit';
import { REPO_ROOT } from '../../scripts/content-sources.mjs';
import { RASTER, sizeOf, webpOf } from './images.mjs';

const el = (tagName, properties, children = []) => ({ type: 'element', tagName, properties, children });
const text = (value) => ({ type: 'text', value });
const toString = (node) => node.value ?? (node.children ?? []).map(toString).join('');
const solid = (node) => node.children.filter((c) => c.type !== 'text' || c.value.trim());

/** Longest label that still fits the label column, in characters. */
const LABEL_MAX = 6;
/** Wider than this, an image needs the full column to be readable. */
const WIDE = 1.9;

async function figure(img, number) {
  const { src, alt = '', title } = img.properties;
  delete img.properties.title;
  const path = decodeURI(src).split('/media/')[1];
  const size = path ? await sizeOf(join(REPO_ROOT, path)) : undefined;
  Object.assign(img.properties, size, { loading: 'lazy', decoding: 'async' });

  const picture = path && RASTER.test(path) ? el('picture', {}, [el('source', { type: 'image/webp', srcSet: webpOf(src) }), img]) : img;
  const caption = title ?? alt;
  const node = el('figure', { className: ['shot'] }, [
    el('button', { type: 'button', className: ['zoom'], ariaLabel: `放大圖 ${number}` }, [picture]),
    el('figcaption', {}, [el('strong', {}, [text(`圖 ${number}`)]), text(caption ? ` ${caption}` : '')]),
  ]);
  node.wide = size && size.width / size.height > WIDE;
  return node;
}

function labelledRows(list) {
  const items = solid(list);
  const split = items.map((li) => {
    // A loose list wraps each item in a paragraph.
    const only = solid(li);
    const [label, next, ...rest] = only.length === 1 && only[0].tagName === 'p' ? only[0].children : only;
    const name = label?.tagName === 'strong' && label.children.length === 1 ? label.children[0].value : undefined;
    if (!name || name.length > LABEL_MAX || next?.type !== 'text' || !next.value.startsWith('：')) return undefined;
    return [label, el('span', { className: ['sr-only'] }, [text('：')]), el('span', {}, [text(next.value.slice(1)), ...rest])];
  });
  if (!items.length || split.includes(undefined)) return;
  list.properties.className = ['rows'];
  items.forEach((li, i) => (li.children = split[i]));
}

/**
 * Ends each step with a button. A step is a numbered h3 in a section of steps, or
 * all of `執行步驟` when it has none. `事前準備` and `驗證` count when there are steps.
 */
function markSteps(tree) {
  const nodes = tree.children;
  const at = (levels, from) => {
    const i = nodes.findIndex((n, j) => j >= from && levels.includes(n.tagName));
    return i < 0 ? nodes.length : i;
  };
  const found = [];
  let procedure = false;
  for (let i = at(['h2'], 0); i < nodes.length; i = at(['h2'], i + 1)) {
    const name = toString(nodes[i]).trim();
    const end = at(['h2'], i + 1);
    const numbered = [];
    if (/步驟$|^安裝$|^維護$/.test(name)) {
      for (let j = at(['h3'], i); j < end; j = at(['h3'], j + 1)) {
        if (/^\d+[.、]/.test(toString(nodes[j]))) numbered.push({ heading: nodes[j], end: Math.min(at(['h3'], j + 1), end) });
      }
    }
    if (numbered.length || name === '執行步驟') procedure = true;
    if (numbered.length) found.push(...numbered);
    else if (['事前準備', '執行步驟', '驗證'].includes(name)) found.push({ heading: nodes[i], end });
  }
  if (!procedure) return;
  // From the last one, so that the earlier positions stay right.
  for (const [i, { heading, end }] of [...found.entries()].reverse()) {
    heading.properties.dataStep = i + 1;
    const button = el('button', { type: 'button', ariaPressed: 'false', dataMarks: i + 1 }, [text('標記完成')]);
    nodes.splice(end, 0, el('p', { className: ['mark'], dataPagefindIgnore: '' }, [button]));
  }
}

export function rehypeWiki() {
  return async (tree) => {
    const dated = tree.children.findIndex((n) => n.tagName === 'blockquote' && /^\s*最後更新：[\d-]+\s*$/.test(toString(n)));
    if (dated >= 0) tree.children.splice(dated, 1);

    const images = [];
    visit(tree, 'element', (node, index, parent) => {
      if (node.tagName === 'ul') labelledRows(node);
      const inner = node.tagName === 'p' ? solid(node) : [];
      if (inner.length === 1 && inner[0].tagName === 'img') images.push({ img: inner[0], index, parent });
    });
    for (const [i, { img, index, parent }] of images.entries()) parent.children[index] = await figure(img, i + 1);

    markSteps(tree);

    // Group each h3 with what follows it, then lay out the groups that qualify.
    const out = [];
    let step;
    const close = () => {
      if (!step) return;
      const shots = step.filter((n) => n.tagName === 'figure');
      const plain = step.every((n) => !['pre', 'table', 'div'].includes(n.tagName));
      if (shots.length === 1 && plain && !shots[0].wide) {
        out.push(el('div', { className: ['step'] }, [el('div', {}, step.filter((n) => n !== shots[0])), shots[0]]));
      } else out.push(...step);
      step = undefined;
    };
    for (const node of tree.children) {
      if (/^h[1-3]$/.test(node.tagName ?? '')) close();
      if (node.tagName === 'h3') step = [];
      (step ?? out).push(node);
    }
    close();
    tree.children = out;
  };
}
