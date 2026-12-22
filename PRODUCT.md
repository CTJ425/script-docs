# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

Astro 7 + Starlight (static output), Node 22. One content collection with a custom
loader reads markdown from the repository root in place. Search is the Pagefind build
that ships with Starlight. Code blocks are Expressive Code.

**Replaced 2026-12-22:** the blog front end (own markdown pipeline, derived colour
system, posts / tools / tags pages, feed) gave way to Starlight, because the content
became procedures looked up during work rather than articles read in date order.

## Users

All read Traditional Chinese:

- **The author, during work** — looking up a procedure, often beside a terminal, and
  needing the right version and the way back if it fails.
- **Engineers with the same task** — arriving from a search or GitHub, deciding whether a
  procedure or script fits their versions and can be trusted in a root shell.
- **Anyone judging the work** — served by the pages being specific and honest, not by
  anything written for them.

**Priority:** in that order.

## Product Purpose

An engineering wiki: SOPs the author runs, condensed vendor install and maintenance
manuals, the scripts written along the way, and notes on decisions and tools.

Success: a reader finds a procedure by product or by search, sees which versions it
applies to and when it was last verified, and follows it to a working result. Adding a
page means adding one markdown file.

## Positioning

1. **Honest status.** Every SOP and manual states whether its steps were run on a real
   system, when, and for which versions. An unverified page says so at the top.
2. **A way back.** Every SOP has a verification and a rollback section.
3. **One source.** A page is a file that reads completely on GitHub. A script's text comes
   only from its README.
4. **CI-gated commands.** Shell syntax and ShellCheck, Docker Compose configs, and every
   `raw.githubusercontent.com` command in the docs are checked in CI.

What this does *not* claim: that a procedure or script works on the reader's machine.

## Content Model

| Kind | Where | Authored as |
| --- | --- | --- |
| SOP | `sops/<domain>/<slug>.md` | frontmatter + fixed H2 order |
| Manual | `manuals/<product>/<slug>.md` | frontmatter + fixed H2 order; sources required |
| Script | `<category>/<project>/README.md` | markdown, no frontmatter |
| Note | `notes/<slug>.md`, `notes/tools/<slug>.md` | frontmatter |

Details, templates and publishing rules are in `SPEC.md`.

## Operating Context

- Readers arrive mid-task, often on a terminal-adjacent second screen, and leave with
  a command on the clipboard that they paste into a root shell.
- Script content is GitHub-flavoured markdown: dense tables, `> [!TIP]` /
  `> [!IMPORTANT]` alerts, long `curl | sudo bash` one-liners with line continuations,
  and relative links written for GitHub. The site rewrites those links: a published
  file or script folder becomes a site route; any other path becomes a GitHub link.
- The repository is both the scripts' source and the site's content. A push to `main`
  republishes.

## Capabilities and Constraints

- **Chrome only in the front end.** `.astro` / `.ts` / `.css` hold the product name,
  the tagline, navigation and UI labels. All prose lives in markdown.
- **A script page says only what its README says.** The front end adds no intro, claim or badge.
- **Real URLs.** Every page is `…/index.html` under a trailing-slash path, so it works
  unchanged on any static host, is indexable, and has its own
  `<title>`, description, canonical and Open Graph tags.
- **Deploy-agnostic.** Origin and base path come from `SITE_URL` / `BASE_PATH`; the
  site is served by Cloudflare Pages at a domain root, and where it is hosted is a
  setting, not an edit.
- **Static build only.** No server, no database. `npm run verify` is the gate.
- **Copy gives exactly what the file says**; `verify-dist` compares every block.
- **Must keep:** light and dark themes, with the stored choice applied before first
  paint so there is no flash.
- **Interface language:** Traditional Chinese (zh-TW). Code, identifiers, commands, file
  paths and log output stay verbatim. English is deferred, not excluded.
- **Deferred (not built):** comments, analytics, generated Open Graph images, an English
  edition. A feed was dropped on 2026-12-22 at the author's request.

## Brand Commitments

- Product name: **ivan note** — the root `README.md`'s H1. The header and every `<title>`
  read it from there, and `verify-dist` asserts it.
- Tagline: the root README's first paragraph.
- Published on Cloudflare Pages. License: MIT.
- No logo, wordmark or illustration exists. The favicon is the binder: a tan square
  with two punched holes.
- The earlier name, **Script Docs**, now names only the repository.

## Evidence on Hand

- Ten or more published scripts with complete READMEs and their real sources.
- Eight SOPs, all `draft` until the author verifies them.
- A real CI workflow (`.github/workflows/ci.yml`) and a real `CHANGELOG.md`.
- **Absent, and not to be fabricated:** install counts, stars, downloads, user
  testimonials, company logos, benchmarks, uptime figures, "trusted by" claims,
  screenshots of the scripts running, and any imagery. The repository contains no
  images at all.

## Product Principles

1. **Look-up first.** A reader arrives with a task. Search, the sidebar and the facts under
   a title come before anything decorative.
2. **Earn the root shell.** Risk, reversibility and `--dry-run` are first-class content.
3. **One source, no drift.** If a sentence would look better restated in a template, it
   belongs in the markdown file.
4. **Honest status.** The site never claims a verification or a freshness the file does not have.
5. **GitHub reads the same.** The repository on its own is a complete copy of the site.
6. **Structure comes from the filesystem.** Groups, URLs and the sidebar are derived from
   folders and files.

## Accessibility & Inclusion

No formal standard was established. Needs that are already real:

- Light and dark themes, with text at 4.5:1 or better in both.
- Long commands stay readable and copyable without a mouse; code scrolls rather than wraps.
- State is a word, never colour alone.
- The interface is zh-TW, so type is sized for CJK glyphs beside Latin monospace.
- Skip link, visible focus and `prefers-reduced-motion` honoured (Starlight provides them).
