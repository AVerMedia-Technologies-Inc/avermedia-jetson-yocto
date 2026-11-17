# Release notes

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
