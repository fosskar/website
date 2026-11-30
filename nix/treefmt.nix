{
  perSystem =
    { config, ... }:
    {
      treefmt = {
        projectRootFile = "flake.nix";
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
        programs = {
          nixfmt.enable = true;
          prettier = {
            enable = true;
            # never reformat code inside markdown fences; it mangles
            # non-yaml syntax like helm's {{ .Values.name }}
            settings.embeddedLanguageFormatting = "off";
          };
        };
      };

      formatter = config.treefmt.build.wrapper;
    };
}
