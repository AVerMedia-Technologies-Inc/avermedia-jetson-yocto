# Release notes

## avermedia_jetson_yocto_yt7.2.1_v1.1.2 (2026-12-17)
- `README.md` lists the layers of the release. For each AVerMedia layer, it
  gives the release tag that the kas configuration pins
- `README.md` gives the default image, `demo-image-reference`, and the
  `-t IMAGE` option of `build.sh`
- Maintenance branches have the full JetPack release in their name, for
  example `JP7.2.1`

## avermedia_jetson_yocto_yt7.2.1_v1.1.1 (2026-12-16)
- Fetch the private layers with `-k`: kas-container does not have the GitHub
  host key, so it cannot fetch them. `build.sh` now checks out all layers on
  the host with the SSH keys and settings of the host, and kas-container only
  builds
- Accept the GitHub host key before kas connects: kas cannot answer the host
  key prompt of a first SSH connection. At the first SSH connection,
  `build.sh` asks you to accept the host key

## avermedia_jetson_yocto_yt7.2.1_v1.1.0 (2026-12-16)
- The BSP is split into the Lite BSP layer `meta-avermedia-tegra-lite-bsp`
  (public) and the Full BSP layer `meta-avermedia-tegra-bsp` (private), at
  AVERMEDIA_YOCTO-R4.1.11.7.2.1.0. `kas/avermedia.yml` pins the Lite layer, and
  `kas/full/meta-avermedia-tegra-bsp.yml` pins the Full layer
- `build.sh` builds the Full BSP by default. Without access to the Full BSP
  layer it stops and tells you to build with `--lite` or to ask AVerMedia for
  access. `--lite` builds the Lite BSP. `README.md` compares the features
  and enhancements of the Lite and the Full BSP
- `meta-avermedia-tegra-bsp` moves to AVERMEDIA_YOCTO-R4.1.11.7.2.1.0, synced
  from AVerMedia JetPack R4.1.11.7.2.1
- `tegra-demo-distro` pin moves from wrynose 0d8797e to 1149640, and the
  upstream layers to its `repos/*` commits (meta-tegra d0d54a8). Upstream
  changes:
  - Kernel: fix CVE-2026-98432 in IPv4
  - OE-Core: security fixes, among them OpenSSH, curl, GnuPG, GLib and BlueZ

## avermedia_jetson_yocto_yt7.2.1_v1.0.0 (2026-11-18)
- First release of `avermedia-jetson-yocto`. It holds `build.sh` and the kas
  configuration that pins each layer of the build. Before this release,
  `build.sh` was in the `meta-avermedia-tegra-bsp` repository
- `build.sh` builds with kas:
  - `-a` runs kas on the host, `-k` runs kas in kas-container
  - `-w` writes the selections to `build/avermedia.yml` and stops before the
    build. `kas build build/avermedia.yml` builds it again without the prompts
  - The layers are checked out into `layers/`, and the build directory is
    `build/`
  - `-i` also installs kas
  - `-r` and `-x` are removed: the kas configuration pins every layer
- A camera layer is offered only when its repository can be checked out. A
  non-interactive build that names a camera which is not available stops with
  an error
