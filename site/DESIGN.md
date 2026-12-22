---
name: ivan note
description: Starlight's default documentation theme with a tan accent, sized for Traditional Chinese
colors:
  accent-light: "#7a5a34"
  accent-low-light: "#eee2d0"
  accent-high-light: "#4a3519"
  accent-dark: "#96703f"
  accent-low-dark: "#33271a"
  accent-high-dark: "#e3c79f"
typography:
  body:
    fontFamily: "system-ui, 'Noto Sans TC', 'PingFang TC', 'Microsoft JhengHei', sans-serif"
    fontSize: "1rem"
    lineHeight: 1.75
  h1:
    fontSize: "1.8125rem"
  h2:
    fontSize: "1.5rem"
  h3:
    fontSize: "1.25rem"
---

# Design

## Overview

An engineering wiki read during work, often beside a terminal. The interface is
Starlight's own: sidebar, search, on-page contents, code blocks and alerts. The site
changes as little of it as possible, so Starlight upgrades stay cheap.

Overrides live in two files: `src/styles/theme.css` (tokens) and
`src/components/PageTitle.astro` (the facts under an SOP or manual title).

## Colors

- The accent is the tan of the favicon. It marks links and the current page.
- Everything else, including the alert colours, is Starlight's palette.
- Light and dark are both supported, following the system until the reader chooses.

## Typography

- System fonts with a CJK stack. No font is downloaded.
- Headings are one step smaller than Starlight's defaults, because Chinese titles are
  dense and script titles run long.

## Components

- **Facts list** (SOPs and manuals): `狀態`, `適用版本`, `最後驗證`, `原廠文件`, in that order.
  Status is always a word, never colour alone.
- **Tool facts** (`notes/tools/`): `使用狀態` and `官方網站`, in the same list style.
- **Status alert**: `草稿` uses the caution alert and `已淘汰` the danger alert. `已驗證` has none.
- **Code block**: shows and copies exactly what the file says. Comments are kept and no
  file name is inferred.
- **Section list** (`/sops/`, `/scripts/`): pages grouped by folder, with their descriptions.
  Pages directly under a section come first,
  without a heading. It is left out of the search index.

## Do's and Don'ts

- Do use Starlight's `--sl-*` tokens in any new style.
- Don't override another Starlight component unless a page cannot do its job without it.
- Don't write reader-facing prose in `.astro`, `.ts` or `.css`. It belongs in markdown.
