import { defineConfig } from "astro/config";
import wikiLinkPlugin from "remark-wiki-link";
import sitemap from "@astrojs/sitemap";
import { unified } from "@astrojs/markdown-remark";
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import {
  noteSlugIndex,
  resolveWikiLink,
  validateWikiLinks,
} from "./src/lib/notes";

// note identity + wikilink resolution live in src/lib/notes.ts; the content
// layer isn't loaded yet at config time, so the slug index comes from the
// filesystem. validation runs here because a config-load throw is the only
// reliable way to fail the build (the remark plugin's throw only gets
// logged by the glob loader, which then ships a stale cached render).
const contentRoot = fileURLToPath(new URL("..", import.meta.url));
const knownSlugs = noteSlugIndex(join(contentRoot, "wiki"));
validateWikiLinks(
  ["wiki", "blog", "projects"].map((d) => join(contentRoot, d)),
  knownSlugs,
);

export default defineConfig({
  site: "https://simon.fosskar.eu",
  // the cv pages are noindex; crawlers must still be allowed to read that
  integrations: [
    sitemap({ filter: (page) => !new URL(page).pathname.startsWith("/cv/") }),
  ],
  // the default html compression drops the line break between text and a
  // tag that starts the next source line, gluing words to links
  compressHTML: false,
  // node_modules is a read-only nix store symlink in the dev shell;
  // keep caches (default node_modules/.astro, node_modules/.vite) outside it
  cacheDir: "./.cache/astro",
  vite: { cacheDir: "./.cache/vite" },
  markdown: {
    // remark plugins need the unified processor; astro's default processor
    // (satteri) doesn't run them
    processor: unified({
      remarkPlugins: [
        [
          wikiLinkPlugin,
          {
            aliasDivider: "|",
            permalinks: [...knownSlugs],
            pageResolver: (name: string) => [resolveWikiLink(name, knownSlugs)],
            hrefTemplate: (permalink: string) => `/wiki/${permalink}/`,
            wikiLinkClassName: "wikilink",
            newClassName: "wikilink",
          },
        ],
      ],
    }),
    shikiConfig: {
      themes: {
        light: "github-light-high-contrast",
        dark: "github-dark-high-contrast",
      },
    },
  },
});
