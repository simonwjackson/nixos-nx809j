# Contributing

- **Hardware support belongs in the port.** A kernel fix, a udev rule or a
  device script helps more people in
  [Reixo0/nx809j-mainline](https://github.com/Reixo0/nx809j-mainline)
  (Fedora and NixOS both use it). This flake reads the port's files from
  the `nx809j-port` input; send the change there, then bump.
- **NixOS integration belongs here**: the module, packaging, the boot
  chain's Nix builds, the docs.
- **No personal setup.** Options for the choices a phone owner makes;
  nothing for one person's shell, users or network.
- **Never commit firmware** or anything built from it, and never push such
  a build to a cache.
- Keep files small (Nix under 800 lines) and say where each ported file
  comes from.

Before a pull request:

```sh
nix flake check          # evaluation; builds only the kernel's .config
nix build .#kernel       # if the kernel or its inputs changed (~1 h)
nix fmt
```

A change that touches the system should also build a configuration with
your phone's firmware:

```sh
nix build .#nixosConfigurations.<yours>.config.system.build.toplevel
```
