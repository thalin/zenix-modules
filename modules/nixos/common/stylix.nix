{
  config,
  pkgs,
  inputs,
  ...
}:
{
  imports = [ inputs.stylix.nixosModules.stylix ];

  stylix = {
    enable = true;
    base16Scheme = "${pkgs.base16-schemes}/share/themes/gruvbox-dark-medium.yaml";
    fonts = {
      monospace = {
        package = pkgs.nerd-fonts.fira-code;
        name = "FiraCode Nerd Font Mono";
      };
      sansSerif = {
        package = pkgs.dejavu_fonts;
        name = "DejaVu Sans";
      };
      serif = {
        package = pkgs.dejavu_fonts;
        name = "DejaVu Serif";
      };
    };
    polarity = "dark";
  };

  # Web terminals (e.g. Pangolin's browser SSH) hardcode "Menlo, ..., 'Courier New',
  # monospace". Courier New resolves to Liberation Mono before the generic
  # monospace is reached, so map Menlo to our Nerd Font to get powerline glyphs.
  fonts.fontconfig.localConf = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <alias binding="same">
        <family>Menlo</family>
        <prefer><family>${config.stylix.fonts.monospace.name}</family></prefer>
      </alias>
    </fontconfig>
  '';
}
