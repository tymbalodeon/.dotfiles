{
  services.hypridle = {
    enable = true;

    settings = {
      general.after_sleep_cmd = "pkill -RTMIN+2 waybar";

      listener = [
        {
          on-timeout = "${../monitors/brightness.nu} dim";
          on-resume = "${../monitors/brightness.nu} restore";
          timeout = 290;
        }

        {
          on-resume = "niri msg action power-on-monitors";
          on-timeout = "niri msg action power-off-monitors";
          timeout = 300;
        }

        {
          on-timeout = "$(${../audio/is-playing.nu}) || systemctl suspend";
          timeout = 600;
        }
      ];
    };
  };
}
