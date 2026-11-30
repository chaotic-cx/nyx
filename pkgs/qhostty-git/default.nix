{
  final,
  gitOverride,
  ...
}:

gitOverride {
  nyxKey = "qhostty_git";
  prev = final.callPackage ./package.nix { };

  manifestPath = "pkgs/qhostty-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "dr460nf1r3";
    repo = "qhostty";
  };
  ref = "main";

  withExtraUpdateCommands = final.writeShellScript "bump-qhostty-zon" ''
    pushd "$_LATEST_PATH"
    cp deps/packages.nix "$_NYX_DIR/$_PKG_DIR/deps.nix"
    popd

    git add "$_PKG_DIR/deps.nix"
  '';
}
