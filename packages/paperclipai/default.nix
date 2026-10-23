# Paperclip (https://paperclip.ing): a control plane for companies of AI
# agents. Upstream ships no Nix packaging and its own `paperclipai update`
# installs into a mutable per-user store, so this builds the published
# paperclipai npm tarball instead. The tarball has no lockfile, so
# ./package-lock.json is generated from its package.json with
# devDependencies dropped:
#
#   tar xzf paperclipai-<version>.tgz && cd package
#   jq 'del(.devDependencies)' package.json > p && mv p package.json
#   npm install --package-lock-only --ignore-scripts
#   jq -f trim-bundled-optionals.jq package-lock.json > <this dir>/package-lock.json
#
# The dependency tree ships prebuilt glibc binaries (embedded Postgres, the
# native runner, the Claude agent SDK, codex), which autoPatchelf fixes up
# for NixOS. It runs on a list of directories rather than the whole tree:
# patching sharp's libvips makes it segfault on load, and it works as shipped
# because node already has libstdc++ loaded.
{ pkgs }:
let
  inherit (pkgs) lib;
in
pkgs.buildNpmPackage rec {
  pname = "paperclipai";
  version = "2026.1012.0";

  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/paperclipai/-/paperclipai-${version}.tgz";
    hash = "sha512-dFAKM7DbuO/S+akBnDLgNShdnsP5vN+XrLi22ec4dEnla3pAgW7gcmaRyDkzJO26T51fbEYerOE+014v3u4udA==";
  };

  # engines: node >= 24.11
  nodejs = pkgs.nodejs_24;
  npmDepsHash = "sha256-yvK7mQrMdeeaH86DHDzTPpuSAPe/gXQiKlwg+xyYngE=";

  postPatch = ''
    ${lib.getExe pkgs.jq} 'del(.devDependencies)' package.json > package.json.new
    mv package.json.new package.json
    cp ${./package-lock.json} package-lock.json
  '';

  # The tarball is already built.
  dontNpmBuild = true;

  nativeBuildInputs = [ pkgs.autoPatchelfHook ];
  dontAutoPatchelf = true;
  buildInputs = [
    pkgs.stdenv.cc.cc.lib
    # libtinfo, for the zsh bundled with codex
    pkgs.ncurses
  ];
  # Embedded Postgres's PL/Perl, PL/Python and PL/Tcl extensions, which
  # Paperclip never loads.
  autoPatchelfIgnoreMissingDeps = [
    "libperl.so.*"
    "libpython3.*"
    "libtcl8.6.so"
  ];

  postFixup = ''
    modules=$out/lib/node_modules/paperclipai/node_modules
    autoPatchelf \
      $modules/@embedded-postgres \
      $modules/@paperclipai/server/dist/vendor \
      $modules/@anthropic-ai \
      $modules/@openai \
      $modules/@cursor \
      $modules/@heif2jpeg
  '';

  meta = {
    description = "Control plane for companies of AI agents";
    homepage = "https://paperclip.ing";
    license = lib.licenses.mit;
    mainProgram = "paperclipai";
    platforms = [ "x86_64-linux" ];
  };
}
