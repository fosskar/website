{ inputs, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    {
      formatter = pkgs.treefmt.withConfig {
        runtimeInputs = [
          pkgs.nixfmt-rs
          pkgs.prettier
        ];

        settings.global.excludes = [
          "*.gitignore"
          "site/.astro/**"
          "site/.cache/**"
          "site/dist"
          "site/dist/**"
          "site/package-lock.json"
          "site/src/generated/**"
          "result"
          "**/result"
          "flake.lock"
        ];

        settings.formatter = {
          nixfmt = {
            command = "nixfmt";
            includes = [ "*.nix" ];
          };
          prettier = {
            command = "prettier";
            options = [
              "--write"
              # never reformat code inside markdown fences; it mangles
              # non-yaml syntax like helm's {{ .Values.name }}
              "--embedded-language-formatting=off"
            ];
            includes = [
              "*.cjs"
              "*.css"
              "*.html"
              "*.js"
              "*.json"
              "*.json5"
              "*.jsx"
              "*.md"
              "*.mdx"
              "*.mjs"
              "*.scss"
              "*.ts"
              "*.tsx"
              "*.vue"
              "*.yaml"
              "*.yml"
            ];
          };
        };
      };

      checks.treefmt = config.formatter.check inputs.self;
    };
}
