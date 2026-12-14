{ inputs, pkgs, ... }:

let
  claude = inputs.claude-code-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Partitions by the labels README.md gives them; hardware-configuration.nix is generated with --no-filesystems
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  networking.hostName = "devbox";
  time.timeZone = "Asia/Tokyo";

  # mDNS: reach the design PC as <name>.local (Penpot MCP), and be reachable as devbox.local
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # GPU firmware and Mesa (Vulkan)
  hardware.enableRedistributableFirmware = true;
  hardware.graphics.enable = true;

  # LLVM and Mesa builds: swap in compressed RAM, and kill the biggest job before the machine freezes
  zramSwap.enable = true;
  systemd.oomd.enableUserSlices = true;

  # Always on
  systemd.targets.sleep.enable = false;

  users.users.sam = {
    isNormalUser = true;
    extraGroups = [ "wheel" "kvm" ];
    linger = true; # Remote Control runs without a login
  };
  security.sudo.wheelNeedsPassword = false; # Claude runs root commands unattended

  environment.systemPackages = [ claude pkgs.helix ];
  programs.git = {
    enable = true;
    config = {
      init.defaultBranch = "main";
      user.name = "sam";
      user.email = "sam@example.com";
    };
  };

  systemd.tmpfiles.rules = [
    "d /home/sam/.claude 0700 sam users -"
    "L+ /home/sam/.claude/settings.json - - - - ${./claude/settings.json}"
    "L+ /home/sam/.claude/CLAUDE.md - - - - ${./claude/CLAUDE.md}"
  ];

  # Remote Control server for ~/project; restarts when claude exits (it does after ~10 min without network)
  systemd.user.services.claude-remote-control = {
    unitConfig.ConditionUser = "sam";
    wantedBy = [ "default.target" ];
    path = [ "/run/wrappers" "/run/current-system/sw" ];
    serviceConfig = {
      WorkingDirectory = "%h/project";
      ExecStart = "${claude}/bin/claude remote-control --name devbox --permission-mode bypassPermissions";
      Restart = "always";
      RestartSec = 30;
    };
  };

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true;
  };
  nix.gc = {
    automatic = true;
    options = "--delete-older-than 14d";
  };

  nixpkgs.config.allowUnfree = true; # claude-code

  system.stateVersion = "26.05";
}
