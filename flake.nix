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

  outputs = inputs@{ logos-module-builder, ... }:
    let
      module = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };

      # monero_node_module's own dependency. Its flake publishes `packages` only, no `config`,
      # so the builder's runners never find tor_module and Basecamp blocks the app as "not
      # installed"; it is handed to Basecamp here, as the node module's lock pins it.
      nodeDeps = system:
        let n = inputs.monero_node_module.inputs;
        in builtins.concatStringsSep " " (map (d: "--dep-package ${d}") [
          "tor_module=${n.tor_module.packages.${system}.lgx}"
        ]);

      # The runners with that dependency.
      withDeps = system: apps:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          wrap = name: program: "${pkgs.writeShellScript name ''
            exec ${program} ${nodeDeps system} "$@"
          ''}";
        in apps // {
          default = apps.default // { program = wrap "monero-wallet-ui" apps.default.program; };
          ui-tests = { type = "app"; program = wrap "monero-wallet-ui-tests" apps.ui-tests.program; };
        };
      uiDevWithDeps = system: ui-dev:
        let pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
        in pkgs.writeShellScriptBin "run-logos-standalone-ui" ''
          exec ${ui-dev}/bin/run-logos-standalone-ui ${nodeDeps system} "$@"
        '';
    in
    module // {
      packages = builtins.mapAttrs (system: packages:
        if system == "x86_64-windows" then packages
        else packages // { ui-dev = uiDevWithDeps system packages.ui-dev; }) module.packages;
      apps = builtins.mapAttrs (system: apps:
        if system == "x86_64-windows" || !(apps ? ui-tests) then apps else withDeps system apps)
        module.apps;
    };
}
