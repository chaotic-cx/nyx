{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.chaotic.qhostty;

  appId = "io.github.dr460nf1r3.qhostty";
  unit = "app-${appId}.service";

  keyValueSettings = {
    listsAsDuplicateKeys = true;
    mkKeyValue = lib.generators.mkKeyValueDefault { } " = ";
  };
  keyValue = pkgs.formats.keyValue keyValueSettings;

  mkShellIntegrationOption =
    option:
    option
    // {
      description = ''
        ${option.description}

        See
        <https://ghostty.org/docs/features/shell-integration#manual-shell-integration-setup>
        for more information.
      '';
    };
in
{
  options.chaotic.qhostty = {
    enable = lib.mkEnableOption "Qhostty";

    package = lib.mkPackageOption pkgs "qhostty_git" { };

    settings = lib.mkOption {
      inherit (keyValue) type;
      default = { };
      example = {
        theme = "catppuccin-mocha";
        font-size = 10;
      };
      description = ''
        Configuration written to {file}`$XDG_CONFIG_HOME/ghostty/config`.

        See <https://ghostty.org/docs/config/reference> for more information.
      '';
    };

    themes = lib.mkOption {
      type = lib.types.attrsOf keyValue.type;
      default = { };
      description = ''
        Custom themes written to {file}`$XDG_CONFIG_HOME/ghostty/themes`.

        See <https://ghostty.org/docs/features/theme#authoring-a-custom-theme> for more information.
      '';
    };

    clearDefaultKeybinds = lib.mkEnableOption "" // {
      description = "Whether to clear default keybinds.";
    };

    installBatSyntax = lib.mkEnableOption "installation of Ghostty configuration syntax for bat" // {
      default = true;
    };

    systemd.enable = lib.mkEnableOption "the Qhostty systemd user service" // {
      default = true;
    };

    enableBashIntegration = mkShellIntegrationOption (
      lib.hm.shell.mkBashIntegrationOption { inherit config; }
    );

    enableFishIntegration = mkShellIntegrationOption (
      lib.hm.shell.mkFishIntegrationOption { inherit config; }
    );

    enableZshIntegration = mkShellIntegrationOption (
      lib.hm.shell.mkZshIntegrationOption { inherit config; }
    );
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = !config.programs.ghostty.enable;
            message = "chaotic.qhostty and programs.ghostty both write ghostty/config. Enable only one.";
          }
        ];

        home.packages = [ cfg.package ];

        chaotic.qhostty.settings = lib.mkIf cfg.clearDefaultKeybinds {
          keybind = lib.mkBefore [ "clear" ];
        };

        xdg.configFile =
          let
            validate =
              file:
              "${lib.getExe cfg.package} +validate-config --config-file=${config.xdg.configHome}/ghostty/${file}";
          in
          lib.mkMerge [
            {
              "ghostty/config" = lib.mkIf (cfg.settings != { }) {
                source = keyValue.generate "ghostty-config" cfg.settings;
                onChange = validate "config";
              };
            }

            (lib.mapAttrs' (name: value: {
              name = "ghostty/themes/${name}";
              value = {
                source = keyValue.generate "ghostty-${name}-theme" value;
                onChange = validate "themes/${name}";
              };
            }) cfg.themes)
          ];
      }

      (lib.mkIf cfg.installBatSyntax {
        programs.bat = {
          syntaxes.ghostty = {
            src = cfg.package;
            file = "share/bat/syntaxes/ghostty.sublime-syntax";
          };
          config.map-syntax = [ "${config.xdg.configHome}/ghostty/config:Ghostty Config" ];
        };
      })

      (lib.mkIf cfg.systemd.enable {
        xdg.configFile."systemd/user/${unit}".source = "${cfg.package}/lib/systemd/user/${unit}";

        xdg.configFile."systemd/user/${unit}.d/overrides.conf".text = ''
          [Unit]
          X-SwitchMethod=keep-old
          X-Reload-Triggers=${
            let
              storePathOf = name: config.xdg.configFile.${name}.source;
            in
            toString (
              lib.optionals (cfg.settings != { }) [ (storePathOf "ghostty/config") ]
              ++ map (name: storePathOf "ghostty/themes/${name}") (lib.attrNames cfg.themes)
            )
          }
        '';

        dbus.packages = [ cfg.package ];
      })

      (lib.mkIf cfg.enableBashIntegration {
        # Order 101 places it right after bash completions, as the Ghostty docs
        # suggest sourcing it as early as possible
        programs.bash.initExtra = lib.mkOrder 101 ''
          if [[ -r "''${GHOSTTY_RESOURCES_DIR}/shell-integration/bash/ghostty.bash" ]]; then
            builtin source "''${GHOSTTY_RESOURCES_DIR}/shell-integration/bash/ghostty.bash"
          fi
        '';
      })

      (lib.mkIf cfg.enableFishIntegration {
        programs.fish.interactiveShellInit = ''
          if test -r "$GHOSTTY_RESOURCES_DIR/shell-integration/fish/vendor_conf.d/ghostty-shell-integration.fish"
            source "$GHOSTTY_RESOURCES_DIR/shell-integration/fish/vendor_conf.d/ghostty-shell-integration.fish"
          end
        '';
      })

      (lib.mkIf cfg.enableZshIntegration {
        programs.zsh.initContent = ''
          if [[ -r "$GHOSTTY_RESOURCES_DIR"/shell-integration/zsh/ghostty-integration ]]; then
            source "$GHOSTTY_RESOURCES_DIR"/shell-integration/zsh/ghostty-integration
          fi
        '';
      })
    ]
  );
}
