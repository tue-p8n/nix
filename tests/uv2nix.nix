# Builds a minimal fixture's venv through the full uv2nix pipeline (workspace
# load -> overlay -> pythonSet -> mkVirtualEnv) and checks that both the
# fixture package and its one tiny pure-Python dependency actually import.
# Kept deliberately light (no torch/CUDA) so it stays fast and doesn't depend
# on PyPI-index reachability beyond a single small wheel (contrast with the
# `test-uv-pytorch.sh`/`test-uv2nix-pytorch.sh` manual smoke tests, which need
# real torch downloads and, for the kernel-run path, a GPU).
{
  pkgs,
  lib,
}:
let
  project = (lib pkgs).uv.readProject ./fixtures/uv2nix-fixture;
  venv = project.mkVenv { editable = false; };
  # An image from a project read with the attribute-set form must evaluate:
  # its project arguments (such as `workspaceRoot`) stay out of the image builder.
  sif =
    ((lib pkgs).uv.readProject { workspaceRoot = ./fixtures/uv2nix-fixture; }).mkSIF
      { accelerator = "cpu"; };
in
assert builtins.isString (builtins.unsafeDiscardStringContext sif.drvPath);
pkgs.runCommand "uv2nix-check" {
  passthru = {
    inherit venv;
  };
} ''
  ${venv}/bin/python -c "import fixture, iniconfig"
  touch $out
''
