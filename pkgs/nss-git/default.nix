{
  gitOverride,
  nyxUtils,
  prev,
  ...
}:

gitOverride {
  nyxKey = "nss_git";
  prev = prev.nss_latest;
  manifestPath = "pkgs/nss-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "mozilla";
    repo = "nss";
  };
  ref = "master";

  postOverride = prevAttrs: {
    preBuild = (prevAttrs.preBuild or "") + ''
      # Keep the dist argument in the form Nixpkgs rewrites to $out.
      substituteInPlace build.sh \
        --replace-fail 'nss_dist_dir="<(DEPTH)/$(relative_to_cwd "$dist_dir")"' 'nss_dist_dir="$dist_dir"'
    '';

    patches = nyxUtils.removeByBaseName "85_security_load_3.85+.patch" (prevAttrs.patches or [ ]) ++ [
      # Add NIX_NSS_LIBDIR fallback for loading libsoftokn3.so and related libs
      # when standard library paths are unavailable (e.g., in Nix isolated environments).
      ./nss-nix-path-PR.patch
    ];
  };
}
