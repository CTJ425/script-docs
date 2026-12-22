# Engineering wiki rebuild on Starlight (SPEC)

- **Status:** Live on `main` since 2026-12-22. Phases 1 to 3 are done except importing older SOPs and manuals (Phase 2, step 4)
- **Last revised:** 2026-12-22 (replaces the Zensical draft)
- **Stack:** Astro 7 + Starlight 0.43, Node 22, Cloudflare Pages. All of it stays in `site/`.

## 1. Goal

Turn **ivan note** from a personal blog into an engineering wiki. Its main content is
SOPs the author has already written and condensed versions of vendor install and
maintenance manuals. The existing scripts and notes stay and become supporting sections.

Success means:

1. A reader can find a procedure by product or by search, see which versions it applies
   to and when it was last verified, and follow it to a working result.
2. Adding a page means adding one markdown file. No navigation list, no index and no
   front-end file changes.
3. Every page still reads completely on GitHub.

### Non-goals

- Moving `AI/`, `container/` or `script/`. Their paths are published install commands,
  and `.claude-plugin/marketplace.json` and `AI/skill/manifest.json` depend on them.
- Browser editing, login or per-page permissions. The site is static and public.
- Copying content into `site/`, or committing generated copies of it.
- Carrying over the current visual design system (derived palette, contrast checker,
  hinge motion). Starlight stays the base; the look is
  recorded in `site/DESIGN.md`.
- Versioned documentation. A page states the versions it applies to instead.

## 2. Why Starlight

| Option | Decision | Reason |
| --- | --- | --- |
| **Starlight** | Chosen | Runs on the Astro version already in use. Sidebar, search, on-page contents and a zh-TW interface are built in |
| Zensical | Rejected | Still beta. Would add a Python toolchain and need a projection step for content outside `docs_dir` |
| Docusaurus | Rejected | React stack. Its main strength, versioned docs, is a non-goal |
| Wiki.js, BookStack | Rejected | Need a server and a database. Only worth it for browser editing or access control |

### Verified by prototype (2026-12-22)

Built with Astro 7.5.3 and Starlight 0.43.4 from this repository's real READMEs:

- A custom content loader can read files **outside** `site/` with no copy step.
- Starlight derives sidebar groups from an entry's `filePath` and its URL from the entry's
  `id`. The loader sets the two separately, so scripts keep their `/scripts/<slug>/` URLs
  while the sidebar groups them by category.
- `lastUpdated` and `editUrl` must be supplied by the loader, because the `filePath` it
  sets is virtual and has no git history.
- GitHub alerts (`> [!NOTE]`) are not converted by default. A remark plugin of about ten
  lines turns them into Starlight asides. It needs `@astrojs/markdown-remark` and
  `markdown.processor: unified({ remarkPlugins })`.
- Chinese headings get usable anchors. Chinese search returns results through Pagefind;
  a nonsense query can still return a weak match.
- Relative links between repository files are **not** rewritten. The site must do it.

Not verified: deployment on Cloudflare Pages, `starlight-llms-txt` and
`starlight-links-validator` with this loader, and image handling.

## 3. Content model

```text
script-docs/
├── sops/<domain>/<slug>.md          own procedures
├── manuals/<vendor-product>/<slug>.md   condensed vendor manuals
├── AI/ container/ script/           scripts, paths unchanged
├── notes/<slug>.md                  former posts/
├── notes/tools/<slug>.md            former tools/
├── pages/home.md
└── site/                            Starlight
```

| Section | Put it here when | URL |
| --- | --- | --- |
| **SOP** | It is a procedure the author runs: ordered steps with a check at the end | `/sops/<domain>/<slug>/` |
| **Manual** | It condenses a vendor's documentation for installing or maintaining a product | `/manuals/<product>/<slug>/` |
| **Script** | The folder holds something executable or a compose file | `/scripts/<slug>/` (unchanged) |
| **Note** | It is background, a decision record or a tool review, not a procedure | `/notes/<slug>/`, `/notes/tools/<slug>/` |

- Domains start as `kubernetes`, `proxmox`, `linux`, `windows`. A new folder becomes a new
  sidebar group with no configuration change.
- If a page has both a vendor procedure and local steps, it is an SOP and links to the manual.
- File and folder names are lowercase ASCII with hyphens. Titles are zh-TW.
- Images sit in an `img/` folder beside the page and are linked relatively.

### Frontmatter for SOPs and manuals

```yaml
---
title: 部署 MetalLB（Layer2）
description: 讓地端 Kubernetes 的 LoadBalancer Service 取得 IP。
status: verified            # draft | verified | deprecated
appliesTo: [Kubernetes 1.36, MetalLB 0.16]
updated: 2026-12-22         # when the content last changed
verified: 2026-12-20        # when the steps were last run; required if status is verified
source:                     # required for manuals
  - title: MetalLB Installation
    url: https://metallb.io/installation/
tags: [kubernetes, network]
---
```

- `status: draft` is the default for anything not run on a real system, including text an
  AI wrote or revised. An agent never sets `verified`; the author does.
- The page shows status, versions, verification date and sources under the title. `draft`
  and `deprecated` also show a warning. A deprecated page links to its replacement in the text.
- The schema enforces these fields, so a missing one fails the build.

### Frontmatter for notes

`title`, `description`, `updated` and `tags`, plus an optional `date` (first published). A page
in `notes/tools/` also has `usage` (`using`, `tried` or `dropped`) and an optional `url`.

### Scripts

READMEs keep their present form: an H1, the `> 最後更新：YYYY-MM-DD` line, and no
frontmatter. The loader takes the title from the H1 and `lastUpdated` from that line. The
`docs.json` sidecar keeps its three keys (`slug`, `tags`, `order`).

The promise that a script page is a byte-for-byte render is dropped. What replaces it: the
text comes only from the README, and the loader changes nothing but the H1 (shown as the
page title), alerts and links.

## 4. Page templates

SOPs use these H2 headings in this order. Extra sections go after them.

1. `## 適用範圍`: when to use it, what it changes, required privileges, and whether it interrupts service.
2. `## 事前準備`: prerequisites, backups, and variables as `export` lines.
3. `## 執行步驟`: numbered steps, each with its expected result where that helps.
4. `## 驗證`: commands that show it worked.
5. `## 復原`: how to undo it, or a plain statement that it cannot be undone.

Manuals use `## 適用版本`, `## 安裝` and/or `## 維護`, `## 常見問題`, `## 原廠文件`.

Writing rules:

- Commands hold no `$` or `#` prompt. Output goes in a separate `text` block.
- Site-specific values are variables. Examples use documentation addresses
  (`192.0.2.0/24`, `example.com`).
- Alerts use GitHub syntax only, never `:::`, so they also render on GitHub.
- Links between pages are relative paths to the `.md` file.

### Before publishing (public repository)

The author confirmed on 2026-12-22 that this content may be public. Each imported page is
still checked, because git history keeps whatever is pushed:

- **Sensitive data:** remove internal addresses, host names, account names, customer names,
  serial numbers, licence keys, credentials, and screenshots showing any of them.
- **Vendor material:** summarise in the author's own words and link to the original. Do not
  paste long passages, diagrams or screenshots from a manual. Do not publish material that
  came from behind a support login or under an NDA.

## 5. Site implementation

Starlight replaces the pages, layouts, components and styles in `site/`. Keeping the folder
and the `dist` output means the Cloudflare Pages settings do not change.

| Part | Plan |
| --- | --- |
| `site/src/content.config.ts` | One `docs` collection with a custom loader over the sections in §3. Per entry it sets `id`, a virtual `filePath`, `lastUpdated` and `editUrl` |
| `site/scripts/content-sources.mjs` | Keep and extend. It already finds scripts, derives slugs, and reads the site name and deployment settings |
| Remark plugins | (1) GitHub alerts to asides. (2) Relative links: published `.md` or script folder to a site route, other repository files to GitHub, images to `/media/` |
| `PageTitle` override | Shows the status, versions, verification date and last update |
| `MarkdownContent` override | Section tabs, contents list, sources of an SOP, enlarged images |
| Rehype plugin | Numbered figures, side-by-side steps, aligned label rows |
| Sidebar | One autogenerated group each for SOP, 原廠手冊, 腳本 and 筆記 |
| Search | Starlight's built-in Pagefind; remove the separate Pagefind step |
| `/media/` | Keep the existing integration that serves repository images |
| RSS | None. The author dropped it on 2026-12-22 |
| Tags | Kept in frontmatter. No tag pages in the first release |
| `llms.txt` | Add with `starlight-llms-txt` if it works with the loader; otherwise defer |

The product name and tagline still come from the root `README.md`.

### Redirects (`site/public/_redirects`)

| From | To |
| --- | --- |
| `/posts/` and `/posts/<slug>/` | `/notes/` and `/notes/<slug>/` |
| `/posts/hello-ivan-note/` and `/about/` | `/`; both described the blog and were removed |
| `/tools/` and `/tools/<slug>/` | `/notes/#tools` and `/notes/tools/<slug>/` |
| `/tags/*` and `/search/` | `/` |
| `/scripts/apollo-windows-vm/` | `/sops/proxmox/apollo-windows-vm/` |

Other `/scripts/<slug>/` URLs do not change. `/rss.xml` is gone and returns 404.

### Checks (`npm run verify`)

| Check | How |
| --- | --- |
| Types, frontmatter | `astro check`, collection schema |
| Internal links and anchors | The remark plugin fails the build on a missing file; `verify-dist.mjs` checks built links and anchors |
| Required H2 headings | `verify-content.mjs`, for SOPs and manuals |
| Prompts in shell blocks, private addresses and `/home/<user>` paths | `verify-content.mjs`. A private address is a warning, since some examples need one |
| Script README rules | Existing `verify-content.mjs` checks |
| Every source has a page, every redirect target exists | `verify-dist.mjs` |

`check-contrast.mjs` and the byte fingerprint check are removed. The CI jobs for shell
scripts, HUD tests, skills, compose files and one-liner URLs stay as they are.

## 6. Phases

Phase 1 was merged to `main` on 2026-12-22 at the author's request, ahead of Phases 2 and 3,
which followed directly on `main`.

### Phase 1: skeleton and one real SOP

1. Replace the front end in `site/` with Starlight: the loader, the remark plugins and the
   `PageTitle` override. The old pages and components are removed here, because their routes
   and collections cannot coexist with Starlight's. Posts, tools, tags and RSS are therefore
   absent from the branch until Phase 2.
2. Publish the existing scripts through it.
3. Move the MetalLB section of `container/k8s_install/README.md` to
   `sops/kubernetes/metallb.md` as the reference page for the template.

**Done when:** the build passes, every current `/scripts/<slug>/` URL still exists, links
and images work, Chinese search finds the MetalLB page, and the author approves the
layout on a preview deployment.

### Phase 2: content

1. Split the rest of the manual sections out of `k8s_install`: KubeVirt, Gateway API,
   TrueNAS CSI, adding nodes and HA, etcd backup. The README keeps the script and links to them.
2. Move `script/apollo-windows-vm/README.md` to `sops/proxmox/`. Keep `set-dpi.cs` at its
   present path, because a published command downloads it. The loader and the root README
   must accept a script folder without a README.
3. Move `posts/` and `tools/` to `notes/`. Update cross-references and image paths.
4. Import the author's older SOPs and vendor manuals in small batches, each page checked
   against §4 and starting as `draft`.

**Done when:** steps 1 to 3 are complete and `npm run verify` passes. Step 4 continues
after launch and does not block it.

### Phase 3: switch over

1. Rewrite the rules in `CLAUDE.md` for the new content model. Update `README.md`,
   `PRODUCT.md`, `site/README.md`, `.impeccable/` and `CHANGELOG.md`.
2. Merge to `main`, then check the live redirects, search and script URLs.

**Rollback:** revert the merge commit. The Cloudflare Pages settings are the same for both
versions, so the previous site rebuilds from the revert.

## 7. Open decisions

Each has a default, so none of them blocks Phase 1.

| Decision | Default |
| --- | --- |
| Product name | Keep **ivan note**; change only the tagline |
| Rule files | Keep the three identical files. Moving to one `AGENTS.md` is a separate change |
| Home page | SOPs by domain and recent updates, both derived, then links to the sections |
| Release | Not cut yet; the wiki is the next major version |
