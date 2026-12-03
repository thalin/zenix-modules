# See also: https://github.com/NixOS/nixpkgs/issues/391622
# Maybe someday I can remove this and go back to using the
# upstream package.
{ pkgs, config, lib, ... }:
let
  version = "2.9.2";
  appimagePath = pkgs.fetchurl {
    url = "https://github.com/bambulab/BambuStudio/releases/download/v02.09.02.62/BambuStudio_ubu24-v02.09.02.62-20261124164959.AppImage";
    hash = "sha256-AanSUXnfZJXss9QCYoIysxoQz/H4mR8FKYg4Ot9oDuo=";
  };
  bambu-studio = pkgs.appimageTools.wrapType2 {
    name = "BambuStudio";
    pname = "bambustudio";
    inherit version;
    appimageContents = pkgs.appimageTools.extract {
      pname = "bambustudio";
      inherit version;
      src = appimagePath;
    };
    src = appimagePath;
    profile = ''
      export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      export GIO_MODULE_DIR="${pkgs.glib-networking}/lib/gio/modules/"
    '';
    extraPkgs = pkgs: with pkgs; [
      cacert
      curl
      glib
      glib-networking
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      webkitgtk_4_1
      libglvnd
      fontconfig
      dejavu_fonts
      liberation_ttf
      libxkbcommon
      hack-font
    ];
  };
  cfg = config.zen.apps.bambustudio;
  inherit (lib) mkEnableOption mkIf;
in
{
  options.zen.apps.bambustudio.enable = mkEnableOption "zen home: bambustudio apps";

  config = mkIf cfg.enable {
    home.packages = [ bambu-studio ];
    home.file.".local/share/applications/bambustudio.desktop".text = ''
      [Desktop Entry]
      Name=BambuStudio
      GenericName=3D Printing Software
      Icon=BambuStudio
      Terminal=false
      Type=Application
      MimeType=model/stl;model/3mf;application/vnd.ms-3mfdocument;application/prs.wavefront-obj;application/x-amf;x-scheme-handler/bambustudio;
      Categories=Graphics;3DGraphics;Engineering;
      StartupNotify=false
    '';
  };
}
