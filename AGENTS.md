# website agent playbook

Personal site published at `https://simon.fosskar.eu`: home page is `fosskar.nix`, plus blog, Obsidian wiki, about page, and printable CV built with Astro and Nix.

## rules

- read `CONTEXT.md` for domain vocabulary (`note`, `section`, `wikilink`, `post`, `project`)
- never render the surname as HTML text anywhere: `Cv.astro` draws it from SVG outlines in `site/src/assets/`
- keep `/cv/` and `/cv/de/` `noindex` and out of the sitemap, and keep `robots.txt` blocking only PDFs so crawlers still see `noindex`
- keep styling hand-written CSS with the `pi-jade` palette and bundled `@fontsource` fonts (no CSS framework, no external font hosts, only sitemap and RSS integrations)
- extend Zod frontmatter schemas in `site/src/content.config.ts` before using a new field
- write tests only for non-obvious logic (`src/lib/` wikilinks, tokenizer, type checks), not styling, layout, or data lists

## architecture

Source routing:

- repo-root content collections: `wiki/` (Obsidian vault), `blog/`, `projects/`
- home-page data source: `fosskar.nix` (evaluated to `site-data.json` by `nix/package.nix`, shown verbatim)
- domain logic & tests: `site/src/lib/` (`notes.ts`, `posts.ts`, `fosskar.ts`, `site-data.ts`, `search.ts`)
- shared markup & layout: `site/src/components/`, `site/src/layouts/Layout.astro`
- Astro & wikilink config: `site/astro.config.ts`
- Nix build & CI: `nix/package.nix`, `nix/devshell.nix`, `nix/treefmt.nix`, `nix/checks.nix`, `nix/effects.nix`

`nix/package.nix` builds in three steps: `website-unwrapped` (Astro build with `SITE_STORE_PATH`), `cv` (headless Chromium printing `/cv/` and `/cv/de/` to PDFs via `@media print`), and `website` (adds PDFs under `cv/` and rewrites the store path in HTML to its own).

## wiki conventions

- terse lowercase prose (keep proper nouns capitalized); open with the reason, not a config dump
- `type` sets layout: `guide` = context -> steps -> `## verify` (one command + expected output); `troubleshooting` = symptom -> cause -> fix; `reference` = annotated list
- anchor config blocks with a comment stating the file, module, or UI path; mark concrete lab values with `(this setup)`
- placeholders use `<angle-brackets>` (`%command%` in Steam is literal)
- cross-link related notes reciprocally under `## related` (`- [[basename|title]]`); put external links in `## references`
- bump `date` only when re-tested; use `h2`/`h3` headings only (`enableToc: false` opts out)

## verification

```bash
nix develop -c sh -c 'cd site && npm test'      # vitest for site/src/lib/ (not in nix flake check)
nix develop -c sh -c 'cd site && npm run build' # fast check after content edits
nix fmt                                         # nixfmt + prettier
nix build --no-link -L .#checks.x86_64-linux.{website,cv,formatting}
```

- `nix flake check` validates builds, schemas, duplicate wiki slugs, and wikilinks, without running `vitest`
- skip `nix flake check` on `x86_64-linux` hosts with `aarch64-linux` `binfmt` enabled (multi-arch `checks`)

## sharp edges

- `nix/package.nix` whitelists repo-root content dirs in a `lib.fileset` union; add any new top-level content dir there or `nix build` drops it silently
- `site/node_modules` is a read-only Nix store symlink: never `npm install` into it or git-track it; update deps with `cd site && npm update --package-lock-only` and re-enter `nix develop` (`site/.npmrc` enforces `min-release-age=3`)
- `wiki/` routes flat as `/wiki/<basename>/` (`wiki/index.md` is excluded via `!index.md`)
- wikilinks run on `@astrojs/markdown-remark` (`markdown.processor` in `site/astro.config.ts`) because Astro 7's default processor skips remark plugins
- HTML built as strings (home page `fosskar.nix`, breadcrumbs, footer) needs global CSS selectors under `.home`/`.crumbs`/`footer`
- `npm run dev` does not generate CV PDFs; only `nix build` / `nix build .#cv` prints them
- self-hosted Liwan loads `/script.js` from the site's own domain
- untracked files in a `jj` workspace are invisible to Nix; use `nix build "path:$PWD"` or commit first
- `nix/effects.nix` runs daily `nixbot` flake-input updates (no deploy effect)
