{
  description = "system configuration";

  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # nixvim and zen-browser deliberately do not follow nixpkgs-unstable, so
    # each drags its own nixpkgs into the lock (zen-browser needs libgbm from
    # unstable). Re-testing `inputs.nixpkgs.follows` for both is an open README
    # item ("inputs that do not follow nixpkgs").
    nixvim = {
      url = "github:nix-community/nixvim";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
    };
    # Theming from host.theme (common/modules/theme, decisions/theming-stylix.md)
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Neovim plugin not in nixpkgs
    claudecode-nvim = {
      url = "github:coder/claudecode.nvim";
      flake = false;
    };
    # Fork carrying a uv2nix flake
    claude-swap = {
      url = "github:klaassen-david/claude-swap?ref=dk/main";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Fork of the nixpkgs plugin, for `pipe_table.cell = "wrapped"`
    render-markdown-nvim = {
      url = "github:klaassen-david/render-markdown.nvim/wrapped-cells";
      flake = false;
    };
    # no remote: the repo lives on olympus; update = commit there, then
    # `nix flake update trainer`
    trainer = {
      url = "git+ssh://dk@dklaassen.de/home/dk/code/trainer";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # the sway overlay (home-manager/modules/agora); like trainer, the repo
    # lives on olympus: update = push there, then `nix flake update agora`
    agora = {
      url = "git+ssh://dk@dklaassen.de/home/dk/code/agora";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs =
    {
      self,
      nixpkgs-unstable,
      home-manager,
      zen-browser,
      nixos-hardware,
      disko,
      agenix,
      stylix,
      ...
    }@inputs:
    let
      # ---------------------------------------------------------------------------
      # Helper — builds a NixOS configuration with home-manager wired in
      # ---------------------------------------------------------------------------
      mkHost =
        {
          host, # hostname string e.g. "olympus"
          hostModules ? [ ], # extra NixOS modules for this host
          hmModules ? [ ], # extra home-manager modules for this host
        }:
        let
          # `host` (the hostname string) only selects the per-host config path below;
          # the evaluated `config.host` struct is forwarded to home-manager from
          # common/host.nix, so it is intentionally not passed as a specialArg here.
          sharedArgs = {
            inherit inputs;
            secretsPath = ./secrets;
          };
        in
        nixpkgs-unstable.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = sharedArgs;
          modules = [
            ./${host}/configuration.nix
            agenix.nixosModules.default
            # also imports its home-manager module for every HM user
            stylix.nixosModules.stylix
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                extraSpecialArgs = sharedArgs;
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "home-manager.bak";
                users.dk.imports = [ ./home-manager/home.nix ] ++ hmModules;
              };
            }
          ]
          ++ hostModules;
        };
    in
    {
      nixosConfigurations = {
        # VPS
        olympus = mkHost {
          host = "olympus";
          hostModules = [
            disko.nixosModules.disko
          ];
          hmModules = [ ];
        };

        # laptop
        hermes = mkHost {
          host = "hermes";
          hostModules = [ nixos-hardware.nixosModules.framework-16-7040-amd ];
          hmModules = [ ./home-manager/modules/desktop ];
        };

        # tower
        hestia = mkHost {
          host = "hestia";
          hmModules = [ ./home-manager/modules/desktop ];
        };

        # implementers: headless agents and builds, outside the mesh
        hephaestus = mkHost {
          host = "hephaestus";
          hostModules = [ disko.nixosModules.disko ];
          # agents outlive an ssh drop
          hmModules = [ ./home-manager/modules/tmux ];
        };
        vulcanus = mkHost {
          host = "vulcanus";
          hostModules = [ disko.nixosModules.disko ];
          hmModules = [
            ./home-manager/modules/tmux
            # kit and supervisor of the Setrapla run come back after a reboot
            ./home-manager/modules/setrapla-kit
          ];
        };
      };
      devShells.x86_64-linux.default = nixpkgs-unstable.legacyPackages.x86_64-linux.mkShell {
        packages = [
          agenix.packages.x86_64-linux.agenix
          nixpkgs-unstable.legacyPackages.x86_64-linux.statix
          nixpkgs-unstable.legacyPackages.x86_64-linux.deadnix
          nixpkgs-unstable.legacyPackages.x86_64-linux.nixd
          nixpkgs-unstable.legacyPackages.x86_64-linux.nixfmt
        ];
      };

      # `nix flake check` builds every host's toplevel — catches eval/build breakage
      # before deploy — and lints the tree with statix.
      checks.x86_64-linux =
        let
          pkgs = nixpkgs-unstable.legacyPackages.x86_64-linux;
        in
        nixpkgs-unstable.lib.mapAttrs (_: cfg: cfg.config.system.build.toplevel) self.nixosConfigurations
        // {
          # statix exits 1 on any lint; statix.toml (cwd-relative, hence the cd)
          # lists the ones this repo declines to follow.
          statix = pkgs.runCommand "statix-check" { nativeBuildInputs = [ pkgs.statix ]; } ''
            cd ${self}
            statix check
            touch $out
          '';

          # VM test of the wireguard mesh (KVM: `nix build .#checks.x86_64-linux.vpn -L`)
          vpn = import ./tests/vpn.nix { inherit pkgs inputs; };

          # nvim starts without errors; keypress-time errors are out of its reach
          nvim = self.nixosConfigurations.hermes.config.home-manager.users.dk.programs.nixvim.build.test;
        };
    };
}
