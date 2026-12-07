{
  description = "Logos monero_wallet_ui — send and receive Monero; balances, history, a reviewed send. Holds no key material.";

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    monero_wallet_backend = {
      url = "github:logos-co/logos-monero-wallet-backend";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
    monero_wallet_core_module.follows = "monero_wallet_backend/monero_wallet_core_module";
    monero_node_module.follows = "monero_wallet_backend/monero_node_module";
  };

  outputs = inputs@{ self, logos-module-builder, ... }:
    let
      module = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };

      # monero_node_module's own dependency. Its flake publishes `packages` only, no `config`,
      # so the builder's runners never find tor_module and Basecamp blocks the app as "not
      # installed"; it is handed to Basecamp here, as the node module's lock pins it: its
      # portable build to the portable runner, as a portable Basecamp loads nothing else.
      nodeDeps = system: portable:
        let n = inputs.monero_node_module.inputs;
        in builtins.concatStringsSep " " (map (d: "--dep-package ${d}") [
          "tor_module=${n.tor_module.packages.${system}.${if portable then "lgx-portable" else "lgx"}}"
        ]);

      # The runners with that dependency: `nix run`, `.#ui-tests`, `.#ui-dev` and
      # `.#ui-dev-portable`.
      runners = system:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          apps = module.apps.${system};
          dev = module.packages.${system};
          wrap = name: program: portable: pkgs.writeShellScript name ''
            exec ${program} ${nodeDeps system portable} "$@"
          '';
          bin = name: program: portable: pkgs.writeShellScriptBin name ''
            exec ${program} ${nodeDeps system portable} "$@"
          '';
        in {
          default = wrap "monero-wallet-ui" apps.default.program false;
          ui-tests = wrap "monero-wallet-ui-tests" apps.ui-tests.program false;
          ui-dev = bin "run-logos-standalone-ui" "${dev.ui-dev}/bin/run-logos-standalone-ui" false;
          ui-dev-portable = bin "run-logos-standalone-ui-portable"
            "${dev.ui-dev-portable}/bin/run-logos-standalone-ui-portable" true;
        };

      # Each runner hands Basecamp tor_module, the portable build to the portable one. Read from
      # the scripts' text, so nothing is built.
      runnersCheck = system:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          tor = inputs.monero_node_module.inputs.tor_module.packages.${system};
          plain = builtins.unsafeDiscardStringContext;
          missing = builtins.filter (r: !(pkgs.lib.hasInfix "--dep-package tor_module=${plain r.lgx.outPath}" (plain r.script.text))) [
            { name = "default"; script = (runners system).default; lgx = tor.lgx; }
            { name = "ui-tests"; script = (runners system).ui-tests; lgx = tor.lgx; }
            { name = "ui-dev"; script = self.packages.${system}.ui-dev; lgx = tor.lgx; }
            { name = "ui-dev-portable"; script = self.packages.${system}.ui-dev-portable; lgx = tor.lgx-portable; }
          ];
        in pkgs.runCommand "monero-wallet-ui-runners" { } (
          if missing == [ ] then ''
            echo "PASS: every runner hands Basecamp tor_module, the portable one its portable build"
            touch $out
          '' else ''
            echo "FAIL: these runners don't hand Basecamp tor_module as built for them: ${toString (map (r: r.name) missing)}"
            exit 1
          '');

      # The backend's slots end to end, against a fake monero_wallet_backend (tests/backend).
      backendTest = system:
        let pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
        in pkgs.stdenv.mkDerivation {
          name = "monero-wallet-ui-backend-test";
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [ ./src ./tests/backend ];
          };
          nativeBuildInputs = [ pkgs.cmake pkgs.qt6.qtbase pkgs.qt6.qtremoteobjects ];
          buildInputs = [ pkgs.qt6.qtbase pkgs.qt6.qtremoteobjects ];
          dontWrapQtApps = true;
          cmakeDir = "../tests/backend";
          cmakeFlags = [ "-DLOGOS_SDK_INCLUDE=${logos-module-builder.inputs.logos-cpp-sdk}/cpp" ];
          doCheck = true;
          checkPhase = "./backend_test";
          installPhase = "touch $out";
        };
    in
    module // {
      packages = builtins.mapAttrs (system: packages:
        if system == "x86_64-windows" then packages
        else packages // {
          ui-dev = (runners system).ui-dev;
          ui-dev-portable = (runners system).ui-dev-portable;
        }) module.packages;
      apps = builtins.mapAttrs (system: apps:
        if system == "x86_64-windows" || !(apps ? ui-tests) then apps
        else apps // {
          default = apps.default // { program = "${(runners system).default}"; };
          ui-tests = { type = "app"; program = "${(runners system).ui-tests}"; };
        })
        module.apps;
      checks = builtins.mapAttrs (system: checks:
        if system == "x86_64-windows" then checks
        else checks // { runners = runnersCheck system; backend = backendTest system; })
        module.checks;
    };
}
