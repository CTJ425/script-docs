<!-- code-review-graph MCP tools -->
## MCP Tools: code-review-graph

This project has a knowledge graph. Explore the codebase with the
code-review-graph MCP tools before Grep/Glob/Read: the graph is faster,
cheaper (fewer tokens), and gives structural context (callers,
dependents, test coverage) that file scanning cannot.

### When to use graph tools FIRST

- **Exploring code**: `semantic_search_nodes_tool` or `query_graph_tool` instead of Grep
- **Understanding impact**: `get_impact_radius_tool` instead of manually tracing imports
- **Code review**: `detect_changes_tool` + `get_review_context_tool` instead of reading entire files
- **Finding relationships**: `query_graph_tool` with callers_of/callees_of/imports_of/tests_for
- **Architecture questions**: `get_architecture_overview_tool` + `list_communities_tool`

Fall back to Grep/Glob/Read **only** when the graph doesn't cover what you need.

### Key Tools

| Tool | Use when |
| ------ | ---------- |
| `detect_changes_tool` | Reviewing code changes — gives risk-scored analysis |
| `get_review_context_tool` | Need source snippets for review — token-efficient |
| `get_impact_radius_tool` | Understanding blast radius of a change |
| `get_affected_flows_tool` | Finding which execution paths are impacted |
| `query_graph_tool` | Tracing callers, callees, imports, tests, dependencies |
| `semantic_search_nodes_tool` | Finding functions/classes by name or keyword |
| `get_architecture_overview_tool` | Understanding high-level codebase structure |
| `refactor_tool` | Planning renames, finding dead code |

### Workflow

1. The graph auto-updates on file changes (via hooks).
2. Use `detect_changes_tool` for code review.
3. Use `get_affected_flows_tool` to understand impact.
4. Use `query_graph_tool` pattern="tests_for" to check coverage.

<!-- docs/site consistency -->
## Content model

The site (**ivan note**) is an engineering wiki that publishes this repository. Every
page is one markdown file, read in place; nothing is copied into `site/`. `SPEC.md`
holds the full content model.

| Section | Source | Put it here when |
| --- | --- | --- |
| **SOP** | `sops/<domain>/<slug>.md` | it is a procedure the author runs: steps, a check, a way back |
| **Manual** | `manuals/<product>/<slug>.md` | it condenses a vendor's install or maintenance documentation |
| **Script** | `<category>/<project>/README.md` (no frontmatter) | the folder holds something executable or a compose file |
| **Note** | `notes/<slug>.md`, `notes/tools/<slug>.md` | it is background, a decision record or a tool review |
| **Home** | `pages/home.md` | — |

- **Frontmatter is enforced by the build** (`site/src/content.config.ts`); unknown keys fail.
- **SOP H2s, in order:** `適用範圍`, `事前準備`, `執行步驟`, `驗證`, `復原`. **Manual H2s:**
  `適用版本`, `安裝` and/or `維護`, `常見問題`, `原廠文件`. Extra sections go after them.
  Copy `sops/kubernetes/metallb.md` as the reference page.
- **An agent never sets `status: verified` or a `verified` date.** It means the steps
  were run on a real system, which only the author can state. Anything an agent wrote or
  revised is `draft`.
- **The repository is public and git keeps what is pushed.** Strip internal addresses,
  host names, accounts, customer names, serials, licence keys and credentials from an
  imported page. Summarise vendor manuals and link to them; never paste long passages.
- Examples use variables or documentation addresses (`192.0.2.0/24`, `example.com`).
- Commands carry no `$` or `#` prompt. Alerts use GitHub syntax, never `:::`.
- **The repo must read completely on GitHub.** Links and images are relative to the file;
  images sit in an `img/` folder beside the page. A link to a missing file fails the build.
- **Reader-facing prose lives in markdown, never in `.astro` / `.ts` / `.css`**, which hold
  UI labels only.
- **Moving or renaming a page** means adding its old URL to `site/public/_redirects`.
- **Never edit generated output**: `site/dist/`, `site/.astro/`.
- A script's `docs.json` sidecar may hold only `slug`, `tags` and `order`.

## One product, one name

The product name is the root `README.md`'s first `#` heading, and its tagline is the
root README's first paragraph. `site/astro.config.mjs` reads both and
passes them to Starlight, so the header, every `<title>` and the repository's front page
cannot drift. `verify-dist` asserts it.

Renaming the product therefore means: edit the root README H1 (and tagline), then
update the headings in `PRODUCT.md` and `site/DESIGN.md`. Nothing in the front end
holds the name.

## Dates

- Every **script README** carries `> 最後更新：YYYY-MM-DD` directly under its H1
  (`verify-content` asserts it). It is maintained by hand: **change a README's
  content and you change that date in the same commit.** The date states when the
  *content* last changed, so a commit that only reformats leaves it alone.
- Every other page has `updated` in its frontmatter, under the same rule.

## Where a new script goes

Every script is `<category>/<project>/README.md` — **exactly two levels**. The first
level is the category and is the only thing that decides the grouping, so choosing
the folder *is* the classification step. No front-end change is ever needed.

| Category | Put it here when the subject is… |
| --- | --- |
| `AI/` | something that plugs into an AI CLI or agent — statuslines, plugins, prompt tooling (`agy`, Claude Code) |
| `container/` | containers or Kubernetes — compose stacks, cluster install, node prep |
| `script/` | a plain script that runs on a host and exits — VM sealing, ISO linking |

- **Classify by the subject, not the file type.** A shell script that builds a
  Kubernetes cluster is `container/` — the subject is the cluster.
- **A fourth category is just a new top-level folder.** It becomes a sidebar group.
- **A folder without a README is not a page.** `script/apollo-windows-vm/` holds only a
  file that a published command downloads; its text is an SOP.
- **The wrong depth fails the build, on purpose**, with the fix spelled out.
- The page URL is `/scripts/<project>/` (the project folder, slugified). Two projects
  that collide fail the build; set `"slug"` in one `docs.json`.
- Re-filing a project is `git mv` plus a sweep of its `raw.githubusercontent.com`
  URLs — those paths are published install commands, so every one of them, in every
  README, page and installer, has to move with the folder.

## Design

`site/DESIGN.md` is the authority; read it before changing anything visual, and update it
in the same commit. Starlight's components and `--sl-*` tokens are used as they are unless
`DESIGN.md` records an override.

## Verify before committing

```bash
cd site && npm ci && npm run verify
```

`verify` = `astro check` (types) + `verify-content` (README dates, page templates, command
format) + `astro build` with the search index + `verify-dist` (the built site: every route
and redirect, every internal link and anchor, page metadata, each command exactly as
written, the sitemap and the search index).

## Deploying

The site is static (`site/dist`). Where it is served from comes from the environment:

| Variable | Meaning | Default |
| --- | --- | --- |
| `SITE_URL` | public origin, e.g. `https://note.example.com` | `CF_PAGES_URL` on Cloudflare Pages; `http://localhost:4321` elsewhere |
| `BASE_PATH` | path prefix, `/` at a domain root | `/` |

Cloudflare Pages: root directory `site`, build command `npm ci && npm run build`,
output directory `dist`, `NODE_VERSION=22`, and `SITE_URL` set to the production domain.

> [!IMPORTANT]
> `CLAUDE.md`, `.cursorrules` and `.windsurfrules` are kept byte-identical.
> Edit one, copy it over the other two in the same commit.
