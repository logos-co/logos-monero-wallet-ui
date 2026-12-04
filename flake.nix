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
    # contracts/intents.lidl, for the backend's modules().bind_intents(): the
    # file only, so nothing of intents_module is built or bundled.
    logos-intents-module = {
      url = "github:logos-co/logos-intents-module";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
  };

  outputs = inputs@{ logos-module-builder, logos-intents-module, ... }:
    let
      module = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };

      # An app whose backend asks for this app's intents through intents_module,
      # for tests/intents.mjs. Not shipped.
      probe = logos-module-builder.lib.mkLogosQmlModule {
        src = ./tests/fixtures/intent-probe;
        configFile = ./tests/fixtures/intent-probe/metadata.json;
        flakeInputs = { inherit logos-module-builder logos-intents-module; };
      };

      # monero_node_module's own dependency. Its flake publishes `packages` only, no `config`,
      # so the builder's runners never find tor_module and Basecamp blocks the app as "not
      # installed"; it is handed to Basecamp here, as the node module's lock pins it.
      nodeDeps = system:
        let n = inputs.monero_node_module.inputs;
        in builtins.concatStringsSep " " (map (d: "--dep-package ${d}") [
          "tor_module=${n.tor_module.packages.${system}.lgx}"
        ]);

      # The runners with that dependency: `nix run .#ui-tests` also opens the probe beside
      # the app, every request opened at once (no click in the probe's screen to wait for).
      withDeps = system: apps:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          wrap = name: program: extra: "${pkgs.writeShellScript name ''
            exec ${program} ${extra} ${nodeDeps system} "$@"
          ''}";
        in apps // {
          default = apps.default // { program = wrap "monero-wallet-ui" apps.default.program ""; };
          ui-tests = {
            type = "app";
            program = wrap "monero-wallet-ui-tests" apps.ui-tests.program
              "--module ${probe.packages.${system}.install} --intents-attention immediate";
          };
        };
      uiDevWithDeps = system: ui-dev:
        let pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
        in pkgs.writeShellScriptBin "run-logos-standalone-ui" ''
          exec ${ui-dev}/bin/run-logos-standalone-ui ${nodeDeps system} "$@"
        '';

      # The four intents through intents_module: the backend module takes deliveries (the glue
      # refuses them all when the backend class has no deliver()), and its own metadata.json,
      # which intents_module reads, provides them.
      intentProvider = system:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          lm = logos-module-builder.inputs.logos-module.packages.${system}.default;
          app = module.packages.${system}.default;
          ext = if pkgs.stdenv.hostPlatform.isDarwin then "dylib" else "so";
        in pkgs.runCommand "monero-wallet-ui-intent-provider" { nativeBuildInputs = [ pkgs.jq lm ]; } ''
          set -euo pipefail
          plugin=${app}/lib/monero_wallet_ui_backend_plugin.${ext}
          methods=$(lm methods "$plugin" --json | jq -c '[.[].name]')
          test "$methods" = '["view_endpoint","deliver"]' \
            || { echo "FAIL: the backend module's methods are $methods"; exit 1; }
          if grep -aq "has no QString deliver" "$plugin"; then
            echo "FAIL: MoneroWalletUiBackend has no deliver(), so every delivery is refused"; exit 1
          fi
          echo "PASS: the backend module hands deliveries to MoneroWalletUiBackend::deliver()"
          meta=${app}/lib/monero_wallet_ui_backend/metadata.json
          jq -e '[.provides[].intent] | contains(["monero.wallet.unlock", "monero.accounts.manage",
                                                  "monero.wallet.send", "monero.wallet.review_send"])' "$meta" > /dev/null \
            || { echo "FAIL: the backend's metadata.json does not provide all four intents"; exit 1; }
          jq -e '[.provides[] | select(.handoff == true) | .intent] | sort == ["monero.accounts.manage", "monero.wallet.send"]' \
            "$meta" > /dev/null \
            || { echo "FAIL: the hand-offs in the backend's metadata.json are not monero.accounts.manage and monero.wallet.send"; exit 1; }
          echo "PASS: the backend's metadata.json provides the four intents, with the same hand-offs"
          touch $out
        '';

      # monero.wallet.unlock's bookkeeping (src/unlock_book.*), without Qt or Basecamp.
      unlockBook = system:
        let pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
        in pkgs.runCommandCC "monero-wallet-ui-unlock-book" { } ''
          $CXX -std=c++17 -Wall -Wextra -Werror -I${./src} ${./tests/unlock_book_test.cpp} ${./src/unlock_book.cpp} -o unlock-book
          ./unlock-book
          touch $out
        '';
    in
    module // {
      packages = builtins.mapAttrs (system: packages:
        if system == "x86_64-windows" then packages
        else packages // {
          intent-probe = probe.packages.${system}.install;
          ui-dev = uiDevWithDeps system packages.ui-dev;
        }) module.packages;
      apps = builtins.mapAttrs (system: apps:
        if system == "x86_64-windows" || !(apps ? ui-tests) then apps else withDeps system apps)
        module.apps;
      checks = builtins.mapAttrs (system: checks:
        if system == "x86_64-windows" then checks else checks // { intent-provider = intentProvider system; unlock-book = unlockBook system; })
        module.checks;
    };
}
