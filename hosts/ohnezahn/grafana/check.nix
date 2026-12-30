{
  python3,
  replaceVars,
  writeShellScriptBin,
}:
let
  endpoints = import ./endpoints.nix;
  check = replaceVars ./check.py {
    inherit (endpoints) lanUrl internalUrl tailnetUrl;
  };
in
writeShellScriptBin "grafana-check" ''
  exec ${python3}/bin/python3 -I -B ${check} "$@"
''
