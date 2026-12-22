---
name: ivan note
description: A vendor-manual binder over Starlight. Orange cover, black facts strip, index tabs, black-barred boxes
colors:
  cover-light: "#f26a1b"
  cover-dark: "#e0650f"
  cover-ink: "#15171a"
  bar-light: "#15171a"
  bar-dark: "#2b3036"
  edge-light: "#15171a"
  edge-dark: "#59616a"
  page-light: "#ffffff"
  page-dark: "#15171a"
  soft-light: "#eceef0"
  soft-dark: "#1e2125"
  rule-light: "#cfd3d8"
  rule-dark: "#3a4047"
  muted-light: "#5b636c"
  muted-dark: "#a4abb3"
  link-light: "#a63d00"
  link-dark: "#ff9d62"
  tab-light: "#e3e6e9"
  tab-dark: "#262a2f"
  danger: "#b3001b"
typography:
  body:
    fontFamily: "'Archivo Variable', 'PingFang TC', 'Noto Sans TC', 'Noto Sans CJK TC', 'Microsoft JhengHei', sans-serif"
    fontSize: "1rem"
    lineHeight: 1.7
  h1:
    fontSize: "clamp(2rem, 1.2rem + 3.2vw, 3.5rem)"
    fontWeight: 900
    lineHeight: 1.2
  h2:
    fontSize: "1.375rem, 1.625rem from 50em"
    fontWeight: 800
  h3:
    fontSize: "1.125rem, 1.25rem from 50em"
    fontWeight: 800
  code:
    fontFamily: "'IBM Plex Mono', ui-monospace, monospace"
    fontSize: "0.875rem"
rounded:
  all: "0"
spacing:
  page-x: "1.25rem phone, 2.25rem tablet, 3rem desktop"
  tabs-height: "2.875rem"
---

# Design

## Overview

An engineering wiki read during work, mostly on a phone or tablet beside a terminal. It
looks like the maintenance binder that ships with a machine: a loud cover that names the
procedure, a strip with the facts to check first, index tabs, and plain ruled pages.

Starlight supplies the structure (sidebar, search, header, footer, theme select). The
look lives in `src/styles/theme.css`; these are our own components and plugins:

| File | What it does |
| --- | --- |
| `src/components/PageTitle.astro` | Cover and facts strip |
| `src/components/MarkdownContent.astro` | Tabs, contents list, `原廠文件`, enlarged image |
| `src/components/StepProgress.astro` | Marks on finished steps, and where to pick up |
| `src/components/ThemeSelect.astro` | One button: light, dark, auto |
| `src/components/TwoColumnContent.astro` | Removes Starlight's fixed right column, so the cover spans the page |
| `src/lib/rehype-wiki.mjs` | Figures, side-by-side steps, aligned rows, the button after each step |

## Colors

- **Orange is the cover and "you are here"** (the light header, the current tab). It is
  not used for decoration, buttons or alerts.
- Text on orange is always `cover-ink`, never white (5.9:1 light, 5.2:1 dark).
- Links use the darker or lighter orange, because the cover orange fails as text.
- The current sidebar and contents entry is inverted: black on white, white on black.
- **Diagonal hatching means unverified.** It appears only behind `草稿，未實機驗證`.
- In dark mode the header turns near-black and the cover alone stays orange.

## Typography

- Latin and digits: Archivo. Code: IBM Plex Mono. Both are self-hosted, Latin subsets only.
- Chinese uses the reader's own system font. No CJK font is downloaded.
- Titles are balanced, and a hyphenated name such as `CRI-O` stays on one line.
- Prose is limited to 44em. Tables, code, rows and figures may use the full column.

## Layout

- Below 72rem: the tabs stick under the header and scroll sideways when they do not fit.
  From 72rem they are replaced by a sticky contents list on the right.
- Below 50rem the sidebar is the menu, with the theme button at its top.
- Without scripts the theme button and the step marks are hidden, since they would do nothing.
- The sidebar has three levels that must not be confused: section (20px, 900, ruled),
  folder (17px, 700) and page (15px, regular, indented; 16px in the phone menu).
- The SOP tabs are shortened: `範圍`, `準備`, `步驟`, `驗證`, `復原`. Other pages use
  their own headings.
- From 46rem, a step with one image and no code or table puts the image beside the text.
  An image wider than 1.9:1 always takes the full column.

## Shapes

- Square corners. Boxes have a 2px border and no shadow; lists use 1px rules.

## Components

- **Facts strip**: status, versions, updated date. Tool notes show usage and the official site.
  Status is always a word. This is the only place it appears on the page.
- **Code block**: a black bar with the language and the copy button. Shows and copies
  exactly what the file says.
- **Alert**: a black bar with the icon and the word (`注意`, `警告`…). `caution`-type
  alerts from GitHub (`[!CAUTION]`) use the danger red.
- **Step mark**: a bordered button after each step, `標記完成`. Marked, it inverts and shows
  the date and time; the tab and contents entry get a check once all their steps are done.
  On the next visit a box above the text names the last finished step and links to the next.
  Marks stay in the browser (`localStorage`). It appears on numbered h3s under a heading
  that ends in `步驟` or is `安裝` / `維護`, and on `事前準備` and `驗證` of the same page.
- **Theme button**: one press moves light, dark, auto. The icon and word show the current mode.
- **Figure**: any image alone in a paragraph. It is numbered; the caption is the image's
  title, or its alt text. Selecting it opens a larger view that can be panned on a phone.
  PNG and JPEG are served as WebP up to 1600px wide.
- **Aligned rows**: a list whose every item is `**label**：text` with a short label.
- **Section list and home page**: ruled rows of title and description, with `草稿` or
  `已淘汰` where it applies. The home page lists SOPs by domain and the latest updates;
  both are derived from the content.

## Do's and Don'ts

- Do set tokens (`--sl-*` first) before writing a new rule.
- Do keep the section and folder links below the title. Don't put a small label above a heading.
- Don't add cards, shadows, rounded corners or a one-sided accent bar.
- Don't use hatching or the cover orange for anything else.
- Don't write reader-facing prose in `.astro`, `.ts` or `.css`. It belongs in markdown.
