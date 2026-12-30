{
  config,
  pkgs',
  lib,
  ...
}:

let
  this = config.cuda;
in
{
  options.cuda = {
    enable = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      description = "Computed flag indicating if CUDA is active.";
    };
    version = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "12.9";
      description = ''
        The CUDA version to use (e.g. `"12.9"`). If `null`, the default
        `cudaPackages` from nixpkgs is used.
      '';
    };
  };

  config = lib.mkIf this.enable (
    let
      selectCudaPkgs =
        version:
        if version == null then
          pkgs'.cudaPackages.pkgs
        else
          let
            tag = builtins.replaceStrings [ "." ] [ "_" ] version;
            attr = "cudaPackages_${tag}";
          in
          if pkgs' ? ${attr} then
            pkgs'.${attr}.pkgs
          else
            throw ''
              accelerators: requested CUDA version "${version}" is unavailable in nixpkgs (`pkgs.${attr}`).
              Available attributes: ${
                lib.concatStringsSep ", " (
                  builtins.filter (n: lib.hasPrefix "cudaPackages_" n) (builtins.attrNames pkgs')
                )
              }
            '';

      selectedPkgs = selectCudaPkgs this.version;
      selectedVersion = lib.versions.majorMinor selectedPkgs.cudaPackages.cudatoolkit.version;
      selectedMajor = lib.versions.major selectedVersion;
      versionedAttr =
        "cudaPackages_${builtins.replaceStrings [ "." ] [ "_" ] selectedVersion}";
      majorAttr = "cudaPackages_${selectedMajor}";

      # symlinkJoin defaults to allowSubstitutes = false. Enable substitution
      # for the merged toolkit outputs without changing other derivations.
      # Apply the same override to the selected minor and major aliases.
      pkgs = selectedPkgs.extend (
        final: prev:
        let
          overrideToolkit =
            scope:
            scope.overrideScope (
              _: cudaPrev: {
                cudatoolkit = cudaPrev.cudatoolkit.override {
                  symlinkJoin =
                    args:
                    final.symlinkJoin (
                      args
                      // {
                        allowSubstitutes = true;
                      }
                    );
                };
              }
            );
        in
        {
          cudaPackages = overrideToolkit prev.cudaPackages;
          ${versionedAttr} = overrideToolkit prev.${versionedAttr};
          ${majorAttr} = overrideToolkit prev.${majorAttr};
        }
      );
      version' = builtins.replaceStrings [ "." ] [ "" ] selectedVersion;
    in
    {
      inherit pkgs;

      name = lib.mkDefault "cu${version'}";

      stdenv = pkgs.cudaPackages.backendStdenv;
      packages = [ pkgs.cudaPackages.cudatoolkit ];
      environment.variables = {
        CUDA_HOME = "${pkgs.cudaPackages.cudatoolkit}";
        CUDA_PATH = "${pkgs.cudaPackages.cudatoolkit}";
        UV_TORCH_BACKEND = "cu${version'}";
        TORCH_DONT_CHECK_COMPILER_ABI = "1";
      };
      shellHook = ''
        # Signal CUDA enabled
        echo " >>> CUDA support enabled (version: ${pkgs.cudaPackages.cudatoolkit.version})"

        # Detect NVIDIA GPU architecture and set TORCH_CUDA_ARCH_LIST for PyTorch
        if command -v nvidia-smi &> /dev/null; then
          arch=$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader | sort -u | head -n 1)
          export TORCH_CUDA_ARCH_LIST="$arch"
          echo " >>> Detected NVIDIA GPU architecture: $arch"
        fi
      '';
      libraries.extraPackages = with pkgs.cudaPackages; [
        cudatoolkit
        cudnn
        nccl
        cuda_cudart
        libcufft
        libcurand
        libcusolver
        libcusparse
      ];
    }
  );
}
