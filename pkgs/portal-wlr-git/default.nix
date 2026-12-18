{
  final,
  prev,
  gitOverride,
  ...
}:

gitOverride {
  newInputs = with final; {
    wayland = wayland_git;
    wayland-protocols = wayland-protocols_git;
    wayland-scanner = wayland-scanner_git;
  };

  nyxKey = "xdg-desktop-portal-wlr_git";
  prev = prev.xdg-desktop-portal-wlr;

  manifestPath = "pkgs/portal-wlr-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "emersion";
    repo = "xdg-desktop-portal-wlr";
  };
  ref = "master";
}
