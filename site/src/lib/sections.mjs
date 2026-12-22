/**
 * The wiki's sections, in sidebar order. `dir` is the first segment of every
 * entry's virtual path and of its URL. Labels are interface text; everything a
 * reader reads as prose lives in the repository's markdown.
 */
export const SECTIONS = [
  { dir: 'sops', label: 'SOP' },
  { dir: 'manuals', label: '原廠手冊' },
  { dir: 'scripts', label: '腳本' },
  { dir: 'notes', label: '筆記' },
];

/** Sections whose pages are procedures and carry the status frontmatter. */
export const PROCEDURE_DIRS = ['sops', 'manuals'];

/** Sections written as markdown with frontmatter; scripts are read from READMEs. */
export const MARKDOWN_DIRS = [...PROCEDURE_DIRS, 'notes'];
