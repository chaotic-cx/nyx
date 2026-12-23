# Working on Chaotic-Nyx

Pedro reviews every change and will NACK code he can’t easily follow. Keep code small and use descriptive names and clear local bindings, especially in Nix.

Save comments for non-trivial code, and write them so they still make sense in 20 years. Trivial comments and comments that rely on PR context are grounds for a NACK.

Credit borrowed code in a comment beside the snippet. Use `Originally from <URL>` for copied code and `Adapted from <URL>` when you change it.

## Lint and format

- Run `nix fmt` to format changes and `nix run ./maintenance#chaotic-nyx.linter` from the repo root before handing them off. The latter is the PR lint command.
- Use descriptive Nix lambda parameters. The linter rejects names of one or two characters, with exceptions for `x`, `xs`, `id`, `k`, and `v`.
- Regenerate generated files with the package's tooling. Follow `.gitattributes` for generated file exclusions.

## Package recipes and manifests

- Build unstable packages with `gitOverride` on top of an existing derivation, preferably from Nixpkgs. See [`mesa_git`](pkgs/mesa-git/default.nix).
- If no suitable stable derivation exists, add one in Chaotic-Nyx and use it as the base for the unstable package. See [`openmohaa`](pkgs/openmohaa/default.nix) and [`openmohaa_git`](pkgs/openmohaa-git/default.nix).
- Follow the package's existing manifest schema and key names. For new packages with pinned sources, keep versions, revisions, and download hashes in `manifest.json` alongside the Nix recipe. Keep related pins in sync.
- Use SRI hashes such as `sha256-…`. Match the hash mode to the fetcher. For example, `fetchurl` hashes the downloaded file, while a typical `fetchFromGitHub` pin hashes the unpacked source tree.
- Keep checked-in files as local Nix paths. A file already in the repo can be referenced directly.

## Avoid import from derivation

Do not use import from derivation (IFD). Evaluation should never build a derivation to read its output.

- If evaluation needs generated data, generate and check it in from the update script. See [the CachyOS kernel updater](pkgs/linux-cachyos/update.nix), which writes the generated Nix configs to `config-nix/`.
- If the output is needed only at build time, consider a hash-pinned fixed-output derivation (FOD). See `fetchCargoVendor` in [the Git package helper](shared/git-override.nix). Reading a FOD's output during evaluation still counts as IFD.

For an occasional flake-wide check when you suspect IFD, run `nix flake show --option allow-import-from-derivation false --all-systems --legacy`.

## Update scripts

- Prefer Bash for package updaters. Expose `passthru.updateScript` as a file built with `writeShellScript` so bump-all can run it with `bash ./result`.
- Use `set -euo pipefail` and set `PATH` from the Nix-packaged tools the script needs. Fetch metadata from the source the package actually tracks. For prebuilt packages, prefer the package repository or archive.
- Treat updater PATH as reproducibility-critical: include every external command in `makeBinPath`, and smoke-test the built script with `env PATH='' "$(command -v bash)" ./result`. This resolves Bash before clearing PATH; the updater then sets its own pinned PATH.
- Every updater must commit the changes it makes before exiting successfully. Commit only the files it changed and follow the package's existing commit message convention. An up-to-date run should exit successfully without a commit.

## Keep changes simple

Reuse existing code and entry points, and avoid unrelated refactors. Keep verification in the build or checks that already own it.

## Docs and commits

- Use **Chaotic-Nyx** as the project name. **Chaotic's Nyx** is also acceptable. Avoid **Nyx** on its own. **Chaotic** is acceptable shorthand, but usually refers to the group or its staff.
- `README.md` is published as HTML. Keep its existing markup and use `<pre lang="…"><code class="language-…">` for code examples.
- Add an `Assisted-by` trailer naming the tool and model when creating a commit with AI assistance.
