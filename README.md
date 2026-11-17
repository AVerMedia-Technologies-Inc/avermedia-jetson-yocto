# AVerMedia Jetson BSP for OpenEmbedded / Yocto

- AVerMedia release: avermedia_jetson_yocto_yt7.2.1_v1.0.0
- JetPack release: 7.2.1

This repository builds OpenEmbedded / Yocto images for AVerMedia Jetson carrier
boards. It holds `build.sh`, the build entry point, and the kas configuration
that pins every layer of the build:

- `meta-avermedia-tegra-bsp` — the BSP layer: carrier board machines, device
  trees, drivers and target services
- `meta-avermedia-camera-*` — camera layers for cameras that need an
  out-of-tree driver, one repository per camera
- the upstream layers: OE4T `meta-tegra`, `tegra-demo-distro` (the
  `tegrademo-extended` distro and the `demo-image-*` images),
  `openembedded-core`, `meta-openembedded` and others

See the README of `meta-avermedia-tegra-bsp` for the supported carrier boards
and for the use of the layer in a build of your own.

## Host requirements

- A Linux host supported by the Yocto Project release in use (wrynose)
- kas; this release is tested with kas 5.4
- SSH access to the AVerMedia repositories on GitHub. kas fetches them with the
  SSH keys of your host user. With `-k`, add the key to ssh-agent, which
  `build.sh` forwards into the container
- github.com in `~/.ssh/known_hosts`. kas cannot answer the host key prompt of
  a first connection; an SSH clone of this repository adds the entry

Install the host packages and kas with:

```
./build.sh -i
```

`-i` installs the build host packages through apt, generates the required
locale and installs kas 5 (5.4 or later) with pipx. With `-k` the build runs
in the kas-container image, and the host only needs kas and Docker or Podman.

## Building

Run `build.sh` from the top of this repository and answer the prompts:

```
./build.sh -a
```

The script checks out the layers into `layers/`, asks for the carrier board,
the module variant and the camera, writes the selections to
`build/avermedia.yml` and builds the image in `build/`.

- `-a` runs kas on the host
- `-k` runs kas in kas-container
- `-w` writes `build/avermedia.yml` and stops before the build

Every prompt has a command line equivalent for unattended builds; run
`./build.sh -h` for the full list. For example:

```
./build.sh -a -m D137 -s 1 -c n
./build.sh -a -m D317+ETH -s 1 -p 0 -c n
./build.sh -a -m D331 -s 0 -P d317gm-sensing-sg3s -c n
```

To build again with the same selections, or to open a shell with the bitbake
environment, give the written file to kas:

```
kas build build/avermedia.yml
kas shell build/avermedia.yml
```

### Camera layers

`build.sh` offers the cameras of the camera layers in `kas/camera/` whose
repository you have access to. A camera layer without access is not offered,
and a non-interactive build that names one of its cameras stops with an error.
Contact AVerMedia for access to a camera layer repository.

One build takes at most one camera layer.

### Per-host settings

A build takes much memory and many cores on the host machine. Put an untracked
`site.conf` in the top of this repository, and `build.sh` links it into the
build directory, where bitbake reads it ahead of `local.conf`. Symlink it to
share one file across work trees. For example:

```
DL_DIR = "/srv/yocto/downloads"
SSTATE_DIR = "/srv/yocto/sstate-cache"
BB_PRESSURE_MAX_MEMORY = "10000"
BB_NUMBER_THREADS = "8"
PARALLEL_MAKE = "-j 14"
```

With `-k` the directory of `site.conf` is mounted into the container under the
same path, so the paths it gives must be in that directory.

## Releases and branches

Every release is tagged, and the tag name is the version in
`- AVerMedia release:` above. The kas configuration of a release pins each
layer to a tagged commit, and the `tag:` lines give the release of each
AVerMedia layer.

- `main` carries the latest JetPack line
- `JP<x.y>` branches carry maintenance releases for an earlier JetPack line

What changed in each release is in `RELEASE_NOTES.md`.

## License

All files in this repository are MIT licensed. The MIT text is in
`COPYING.MIT`. The layers that the kas configuration checks out have their own
licenses; see each layer.
