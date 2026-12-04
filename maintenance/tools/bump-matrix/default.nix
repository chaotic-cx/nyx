{
  lib,
  nyxUtils,
  writeText,
  dry-build,
}:
let
  inherit (dry-build.passthru) groupedBuildable packagesEval;

  updaterAliases = builtins.groupBy (entry: entry.cmd.this) (
    builtins.filter (entry: entry.cmd.updatable or false) packagesEval
  );

  groupedUpdaters = lib.imap0 (
    index: group:
    lib.concatMap (
      command:
      let
        aliases = updaterAliases.${command.this} or [ ];
      in
      lib.optional (aliases != [ ]) {
        group = toString index;
        entry = lib.findFirst (alias: alias.cmd.key == command.key) (builtins.head aliases) aliases;
      }
    ) group
  ) groupedBuildable;

  uniqueUpdaters = nyxUtils.uniqueByString (
    updater: builtins.unsafeDiscardStringContext (toString updater.entry.drv.updateScript)
  ) (lib.concatLists groupedUpdaters);
  updatersByGroup = builtins.groupBy (updater: updater.group) uniqueUpdaters;
  groupedUpdatableKeys = lib.imap0 (
    index: _group: map (updater: updater.entry.cmd.key) (updatersByGroup.${toString index} or [ ])
  ) groupedBuildable;
in
writeText "chaotic-bump-matrix.json" (
  lib.generators.toJSON { } (builtins.filter (group: group != [ ]) groupedUpdatableKeys)
)
