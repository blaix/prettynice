{
  description = "Prettynice - a full-stack web framework for Gren";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    # pointing at main because `--check` isn't released yet.
    gren-format = {
      url = "github:gilramir/gren-format/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, gren-format, ... }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
      pkgsFor = system: nixpkgs.legacyPackages.${system};

      # The dev shell's tools. git isn't here on purpose, to force the system's
      # git (with the user's configs, etc.) to be used.
      devToolsFor = pkgs: [
        gren-format.packages.${pkgs.stdenv.hostPlatform.system}.default
        pkgs.fd
        pkgs.gren
        pkgs.just
        pkgs.nixfmt
        pkgs.nodejs_24
        pkgs.prefetch-npm-deps
      ];

      # An npm cache of the packages in the init template's lockfile, so the
      # tests can install a new app's packages without a network.
      # `just lock-template` updates the hash.
      templateNpmDepsFor =
        pkgs:
        pkgs.fetchNpmDeps {
          name = "prettynice-template-npm-deps";
          src = pkgs.lib.fileset.toSource {
            root = ./templates/init;
            fileset = ./templates/init/package-lock.json;
          };
          # Version 2 also caches the packages' registry metadata, which npm
          # needs to resolve the template's version ranges offline.
          fetcherVersion = 2;
          hash = pkgs.lib.fileContents ./templates/init-npm-deps.hash;
        };

      # A check that runs `just <recipe>` on a writable copy of the source, in
      # the sandbox: the recipe is the single definition of what's checked.
      justCheck =
        pkgs: recipe:
        pkgs.runCommand "prettynice-${recipe}"
          {
            nativeBuildInputs = devToolsFor pkgs;
          }
          ''
            cp -r ${./.} src
            chmod -R u+w src
            cd src
            export HOME=$TMPDIR
            # npm writes to its cache, and the store is read-only.
            cp -r ${templateNpmDepsFor pkgs} $TMPDIR/npm-cache
            chmod -R u+w $TMPDIR/npm-cache
            export npm_config_cache=$TMPDIR/npm-cache
            # There's no network here, so don't let npm wait for one.
            export npm_config_offline=true
            just ${recipe}
            touch $out
          '';
    in
    {
      # `nix flake check` runs these in the sandbox.
      checks = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        nixpkgs.lib.genAttrs [
          "lint"
          "test"
        ] (justCheck pkgs)
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          default = pkgs.mkShell {
            packages = devToolsFor pkgs;
          };
        }
      );

      formatter = forAllSystems (system: (pkgsFor system).nixfmt);
    };
}
