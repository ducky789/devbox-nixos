{
  description = "devbox: headless machine that runs Claude Code";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    claude-code-nix.url = "github:sadjow/claude-code-nix";
  };

  outputs = inputs: {
    nixosConfigurations.devbox = inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [ ./configuration.nix ./hardware-configuration.nix ];
    };
  };
}
