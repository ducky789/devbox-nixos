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
    openssh.authorizedKeys.keyFiles = [ ./authorized_key.pub ];
  };
  security.sudo.wheelNeedsPassword = false; # Claude runs root commands unattended

  # Operated over SSH, by key only
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  environment.systemPackages = [ claude pkgs.helix pkgs.zellij ]; # zellij keeps claude running when SSH drops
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
    "d /home/sam/.config 0755 sam users -"
    "d /home/sam/.config/zellij 0755 sam users -"
    "L+ /home/sam/.config/zellij/config.kdl - - - - ${./zellij/config.kdl}"
  ];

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
