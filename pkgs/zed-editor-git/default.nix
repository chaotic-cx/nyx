{
  prev,
  gitOverride,
  rustPlatform_latest,
  ...
}:

gitOverride (current: {
  nyxKey = "zed-editor_git";
  prev = prev.zed-editor;

  newInputs = {
    rustPackages_1_100 = {
      rustPlatform = rustPlatform_latest;
    };
  };

  manifestPath = "pkgs/zed-editor-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "zed-industries";
    repo = "zed";
    fetchSubmodules = true;
  };

  postOverride = prevAttrs: {
    env = prevAttrs.env // {
      RELEASE_VERSION = "";
      ZED_COMMIT_SHA = current.rev;
    };

    installPhase =
      builtins.replaceStrings [ "zed-remote-server-stable-$version" ] [ "zed-remote-server-dev-build" ]
        (
          builtins.replaceStrings [ "dev.zed.Zed.desktop" ] [ "dev.zed.Zed-Dev.desktop" ] (
            builtins.replaceStrings [ "$release_target/remote_server" ] [ "$release_target/remote-server" ]
              prevAttrs.installPhase
          )
        );
    # Nothing wrong on it, just saving compilation time for me!
    dontCheck = true;
    doInstallCheck = false;
    doCheck = false;
  };

  cargoDepsOverride =
    cargoArgs:
    cargoArgs
    // {
      postBuild = ''
        rm -rf $out/git/*/candle-book/
      '';
    };
})
