# OpenRig (https://github.com/mvschwarz/openrig): runs teams of Claude Code /
# Codex agents in tmux. Upstream ships no Nix packaging, so this builds the
# published @openrig/cli npm tarball, which already bundles the daemon, web UI
# and TUI. The tarball has no lockfile, so ./package-lock.json is generated
# from its package.json with devDependencies dropped:
#
#   tar xzf cli-<version>.tgz && cd package
#   jq 'del(.devDependencies)' package.json > p && mv p package.json
#   npm install --package-lock-only --ignore-scripts
{ pkgs }:
let
  inherit (pkgs) lib;
in
pkgs.buildNpmPackage rec {
  pname = "openrig";
  version = "0.6.14";

  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@openrig/cli/-/cli-${version}.tgz";
    hash = "sha512-NVG3qEe1xTbG/5Edurf288AUNFw6swN4v72cGg8Ekh9jaZXD7+pen8Diak2RFTNMj3YPoRcLRI1s6gZx6wwrgg==";
  };

  nodejs = pkgs.nodejs_22;
  npmDepsHash = "sha256-q8LWQ3J06PAKcg/2hwjmBA7+G/9o4T5oyAGwOMk4C4k=";

  postPatch = ''
    ${lib.getExe pkgs.jq} 'del(.devDependencies)' package.json > package.json.new
    mv package.json.new package.json
    cp ${./package-lock.json} package-lock.json
  '';

  # The tarball is already built.
  dontNpmBuild = true;

  # rig drives agents through tmux.
  postFixup = ''
    for bin in $out/bin/*; do
      wrapProgram "$bin" --suffix PATH : ${lib.makeBinPath [ pkgs.tmux ]}
    done
  '';

  meta = {
    description = "Define a team of coding agents in YAML and run it as one system";
    homepage = "https://openrig.dev";
    license = lib.licenses.asl20;
    mainProgram = "rig";
    platforms = lib.platforms.unix;
  };
}
