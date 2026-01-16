{
  description = "Flamenco - Blender's render farm manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        version = "3.8.2";

        # Fetch and extract the source
        flamencoSrc = pkgs.stdenv.mkDerivation {
          pname = "flamenco-src";
          inherit version;

          src = pkgs.fetchurl {
            url = "https://projects.blender.org/studio/flamenco/archive/v${version}.tar.gz";
            hash = "sha256-fkR9KxXIjGoXCgklVYg4TexbDIQBvvbguPt2F9VtqLE=";
          };

          phases = [ "unpackPhase" "installPhase" ];

          unpackPhase = ''
            tar -xzf $src
          '';

          installPhase = ''
            mv flamenco $out
          '';
        };

        # Build the webapp (needs yarn/node)
        webapp = pkgs.mkYarnPackage {
          pname = "flamenco-webapp";
          inherit version;

          src = "${flamencoSrc}/web/app";

          buildPhase = ''
            runHook preBuild
            export HOME=$(mktemp -d)
            cd deps/flamenco-manager
            yarn build --outDir $out --base=/app/ --logLevel warn
            runHook postBuild
          '';

          installPhase = "true";
          distPhase = "true";
          doDist = false;
        };

        # Main Flamenco package
        flamenco = pkgs.buildGoModule {
          pname = "flamenco";
          inherit version;

          src = flamencoSrc;

          vendorHash = "sha256-QOlEo9/N9eNjhwM+2ce7IeqyxD3x3rbjXqA89T/uzPo=";

          # Allow network access during the goModules phase to run go mod tidy
          proxyVendor = true;

          # Disable CGO as specified in the Makefile
          env.CGO_ENABLED = "0";

          # Copy the pre-built webapp into the static directory
          preBuild = ''
            mkdir -p web/static
            cp -r ${webapp}/* web/static/ || true
          '';

          # Set the version info via ldflags
          ldflags = [
            "-s"
            "-w"
            "-X projects.blender.org/studio/flamenco/internal/appinfo.ApplicationVersion=${version}"
            "-X projects.blender.org/studio/flamenco/internal/appinfo.ApplicationGitHash=v${version}"
            "-X projects.blender.org/studio/flamenco/internal/appinfo.ReleaseCycle=release"
          ];

          subPackages = [
            "cmd/flamenco-manager"
            "cmd/flamenco-worker"
          ];

          meta = with pkgs.lib; {
            description = "Blender's render farm management software";
            homepage = "https://flamenco.blender.org/";
            license = licenses.gpl3Plus;
            maintainers = [];
            platforms = platforms.linux ++ platforms.darwin;
          };
        };

      in {
        packages = {
          default = flamenco;
          inherit flamenco webapp;
        };

        apps = {
          flamenco-manager = {
            type = "app";
            program = "${flamenco}/bin/flamenco-manager";
          };
          flamenco-worker = {
            type = "app";
            program = "${flamenco}/bin/flamenco-worker";
          };
          default = self.apps.${system}.flamenco-manager;
        };

        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            go
            nodejs
            yarn
            gnumake
          ] ++ [ flamenco ];
        };
      }
    );
}
