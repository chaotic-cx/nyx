{ prev, gitOverride, ... }:

gitOverride {
  nyxKey = "jujutsu_git";
  prev = prev.jujutsu;

  manifestPath = "pkgs/jujutsu-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "jj-vcs";
    repo = "jj";
  };

  preOverride = _prevAttrs: {
    cargoPatches = [ ];
    patches = [ ];
  };
  postOverride = prevAttrs: {
    doCheck = false;
    dontVersionCheck = true;
    env = prevAttrs.env // {
      LIBGIT2_NO_VENDOR = "0";
    };

    # Upstream replaced mkdocs.yml with an Astro site; the inherited
    # nixpkgs recipe still runs `mkdocs build` in preBuild.
    preBuild = "";
    nativeBuildInputs = builtins.filter (
      input: builtins.isNull (builtins.match ".*(mkdocs|mike|mdx-).*" (builtins.toString input))
    ) prevAttrs.nativeBuildInputs;
    postInstall =
      builtins.replaceStrings [ "mv $name $doc/share/doc" ] [ "cp -r docs/. $doc/share/doc/" ]
        prevAttrs.postInstall;
  };
}
