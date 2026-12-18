# Contributing

- **Hardware support belongs upstream.** A kernel fix helps more people in
  [linux-perpetua](https://github.com/denialwm/linux-perpetua), and a
  userland service in [Phonewave](https://github.com/denialwm/phonewave).
  A udev rule or device script that this flake reads from
  [Reixo0/nx809j-mainline](https://github.com/Reixo0/nx809j-mainline)
  (the `nx809j-port` input) goes there; then bump
  ([tracking.md](tracking.md)).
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
