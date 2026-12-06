{pkgs, ...}: {
  environment.systemPackages = with pkgs; [
    lutris
    wineWow64Packages.staging
    winetricks
  ];

  hardware.graphics.enable32Bit = true;

  programs = {
    gamemode.enable = true;

    steam = {
      dedicatedServer.openFirewall = true;
      enable = true;
      package = pkgs.steam.override {extraArgs = "-system-composer";};
      remotePlay.openFirewall = true;
    };
  };
}
