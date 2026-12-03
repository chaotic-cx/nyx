{
  lib,
  fetchurl,
  fetchgit,
  unzip,
  python3,
  runCommand,
  subprojects ? (lib.importJSON ./manifest.json).subprojects,
}:
let
  isGit = data: (data.type or "file") == "git";
  fetchSub =
    data:
    if isGit data then
      fetchgit {
        inherit (data) url rev hash;
      }
    else
      fetchurl {
        inherit (data) url hash;
      };

  cacheSubproject =
    data:
    let
      dir = data.directory;
      src = fetchSub data;
      patch = data.patch or null;
      unpack =
        if isGit data then
          ''
            mkdir -p "$out/${dir}"
            cp -R ${src}/. "$out/${dir}/"
          ''
        else if lib.strings.hasSuffix ".zip" data.url then
          ''
            tmp=$(mktemp -d)
            unzip -q ${src} -d "$tmp"
            mkdir -p "$out/${dir}"
            root="$tmp"
            if [ "$(find "$tmp" -mindepth 1 -maxdepth 1 | wc -l)" -eq 1 ] && [ -d "$(find "$tmp" -mindepth 1 -maxdepth 1)" ]; then
              root=$(find "$tmp" -mindepth 1 -maxdepth 1)
            fi
            cp -R "$root"/. "$out/${dir}/"
            rm -rf "$tmp"
          ''
        else
          ''
            mkdir -p "$out/${dir}"
            tar -xzf ${src} -C "$out/${dir}" --strip-components=1
          '';
      addPatch =
        if patch == null then
          ""
        else
          ''
            cp ${fetchurl { inherit (patch) url hash; }} "$out/${patch.filename}"
          '';
    in
    unpack + addPatch;

  commands = map cacheSubproject (lib.attrValues subprojects);
in
runCommand "mangohud-package-cache"
  {
    nativeBuildInputs = [
      unzip
      python3
    ];
  }
  ''
    mkdir -p $out
    ${lib.concatStringsSep "\n" commands}
    chmod -R u+w $out


    patchShebangs "$out/basu/src/basic/generate-gperfs.py" \
      "$out/basu/src/basic/generate-cap-list.sh" \
      "$out/basu/src/basic/generate-errno-list.sh"
  ''
