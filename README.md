# AVerMedia Yocto Image Builder for Jetson Carrier Boards

- AVerMedia release: avermedia_jetson_yocto_yt7.2.1_v1.1.2
- JetPack release: 7.2.1

This repository builds OpenEmbedded / Yocto images for AVerMedia Jetson carrier
boards. It holds `build.sh`, the build entry point, and the kas configuration
that pins every layer of the build:

- `meta-avermedia-tegra-lite-bsp` — the Lite BSP layer (public): carrier board
  machines, device trees, drivers and target services for the carrier board
  bring-up and the public peripherals
- `meta-avermedia-tegra-bsp` — the Full BSP layer (private), on top of the Lite
  layer: AVerMedia proprietary peripherals, daughter boards, tools, tuning and
  more fixes. See
  [What the Lite BSP and the Full BSP include](#what-the-lite-bsp-and-the-full-bsp-include)
- `meta-avermedia-camera-*` — camera layers (private) for cameras that need an
  out-of-tree driver, one repository per camera
- the upstream layers: OE4T `meta-tegra`, `tegra-demo-distro` (the
  `tegrademo-extended` distro and the `demo-image-*` images),
  `openembedded-core`, `meta-openembedded` and others

See the README of `meta-avermedia-tegra-lite-bsp` for the supported carrier
boards and for the use of the layers in a build of your own.

## Layers

This table shows the layers of this release. The AVerMedia layers are pinned
to a release tag. The upstream layers are pinned to the commits that
`tegra-demo-distro` uses.

| Layer | Release tag | Access | Description |
|---|---|---|---|
| meta-avermedia-tegra-lite-bsp | AVERMEDIA_YOCTO-R4.1.11.7.2.1.0 | Public | Lite BSP layer |
| meta-avermedia-tegra-bsp | AVERMEDIA_YOCTO-R4.1.11.7.2.1.0 | Private | Full BSP layer |
| meta-avermedia-camera-sensing-sg3s | avermedia_sensing_sg3s_yt7.2.1_v1.0.2 | Private | Sensing SG3S camera layer |
| tegra-demo-distro | — | Public | OE4T reference distro and `demo-image-*` images |
| meta-tegra | — | Public | OE4T BSP layer, L4T R39.2.1 / JetPack 7.2.1 |

## What the Lite BSP and the Full BSP include

By default `build.sh` builds the Full BSP: the Lite BSP layer and the Full BSP
layer on top of it. The Full BSP needs access to the private
`meta-avermedia-tegra-bsp` repository. Without access, the build stops and
tells you to build the Lite BSP or to [contact AVerMedia][support] for access.

`--lite` builds with the Lite BSP layer only. `build.sh` then offers only the
features of the Lite BSP, and the image reports the release with a `_LITE`
suffix in `/etc/avt_tegra_release`.

### Feature Comparison

The Lite BSP and the Full BSP support different hardware and functions. This
table shows the peripherals, daughter boards, cameras and tools that each BSP
supports.

| Feature | Lite BSP | Full BSP |
|---|---|---|
| Basic carrier board support and standard peripherals ¹ | Yes | Yes |
| Cameras of the AVerMedia camera layers ² | — | Yes |
| Raspberry Pi Camera Module v2 / v3 (Orin NX / Nano carrier boards except D135) | — | Yes |
| AVerMedia OOB (Out-Of-Band) utility for remote management | — | Yes |
| D131S / D331 / D333: RS-232 / RS-422 / RS-485 serial ports of the F1R4D daughter board | — | Yes |
| D333: CAN-FD ports of the F8G7C daughter board | — | Yes |
| D315: Onboard audio (TLV320AIC3101 codec) | — | Yes |
| D331: Integrated chassis fan control with Jetson module fan management | — | Yes |

¹ The README of `meta-avermedia-tegra-lite-bsp` lists them.

² A camera layer also needs access to its repository. See
[Add camera support](#add-camera-support).

### Enhancements

Both BSPs have the functions in this table. The Full BSP makes them more
reliable, faster or easier to use.

| Enhancement | Lite BSP | Full BSP |
|---|---|---|
| RT kernel tuning: lower real-time latency ³ | — | Yes |
| AGX Thor: Enhanced flashing workflow with automatic reboot | — | Yes |
| USB Ethernet (RNDIS): the host keeps the same network interface after each reboot | — | Yes |
| Intel AX210 Wi-Fi / Bluetooth: more reliable boot and Bluetooth start-up | — | Yes |
| Initrd flash: more reliable flashing of Jetson Orin modules | — | Yes |

³ Both BSPs build the RT kernel (`build.sh -T y`). The Full BSP adds the kernel
configuration and the scheduler tuning.

## Add camera support

A camera that needs an out-of-tree driver comes in its own camera layer. Each
camera layer is in a private AVerMedia repository; [contact AVerMedia][support]
for access. With the Full BSP, `build.sh` offers the cameras of the camera
layers in `kas/camera/` whose repository you have access to. A camera layer
without access is not offered, and a non-interactive build that names one of its
cameras stops with an error.

One build takes at most one camera layer.

A camera layer can also use layers from the camera vendor, for example an SDK.
They are in `kas/camera/<camera layer>/*.yml`. You get access to them from the
camera vendor, not from AVerMedia. `build.sh` adds each of these layers that it
can check out, and builds without the others.

## Prepare the build host

`build.sh` builds in one of two ways:

- `-a` runs kas on the host. The host needs the build host packages of the
  Yocto Project release in use (wrynose) and kas 5.4 or later.
  `./build.sh -i` installs the host packages through apt, generates the
  required locale and installs kas with pipx.
- `-k` runs the build in the kas-container image. The host needs kas 5.4 or
  later, git, an SSH client and Docker or Podman. Install kas with
  `pipx install 'kas>=5.4,<6'`, or with `./build.sh -i`, which also installs
  the host packages of `-a`.

### Get access to the private layers

The Full BSP layer and the camera layers are private. kas fetches them over
SSH on the host, also with `-k`, so your GitHub account needs access to them,
and its SSH key must be on the host. At the first connection, `build.sh` asks
you to accept the GitHub host key. An unattended build, such as a CI job,
cannot answer this prompt. Run `ssh -T git@github.com` one time as the build
user before.

If your network blocks SSH on port 22, add to `~/.ssh/config`:

```
Host github.com
  HostName ssh.github.com
  Port 443
  User git
```

## Build an image

Run `build.sh` from the top of this repository and answer the prompts:

```
./build.sh -a
```

The script checks out the layers into `layers/`, asks for the carrier board,
the module variant and the camera, writes the selections to
`build/avermedia.yml` and builds the image in `build/`.

The default image is `demo-image-reference` of `tegra-demo-distro`. It is a
reference image for evaluation and test, with test tools for CUDA, TensorRT,
VPI, multimedia and cameras. The distro is `tegrademo-extended`.

- `-a` runs kas on the host
- `-k` runs kas in kas-container
- `-w` writes `build/avermedia.yml` and stops before the build
- `-t IMAGE` builds a different image recipe
- `--lite` builds the Lite BSP

Every prompt has a command line equivalent for unattended builds; run
`./build.sh -h` for the full list. For example:

```
./build.sh -a -m D137 -s 1 -p 0 -T n -c n
./build.sh -a -m D317+ETH -s 1 -P 0 -T n -c n
./build.sh -a -m D331 -s 0 -f n -q 10 -P d317gm-sensing-sg3s -T n -c n
./build.sh -a --lite -m D331 -s 0 -q 10 -T n -c n
```

To build again with the same selections, or to open a shell with the bitbake
environment, give the written file to kas:

```
kas build build/avermedia.yml
kas shell build/avermedia.yml
```

### Set the memory, cores and cache directories of your host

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

## Versions and branches

Every release is tagged, and the tag name is the version in
`- AVerMedia release:` above. The kas configuration of a release pins each
layer to a tagged commit, and the `tag:` lines give the release of each
AVerMedia layer.

- `main` carries the latest JetPack line
- `JP<version>` branches, for example `JP7.2.1`, carry maintenance releases
  for an earlier JetPack release

What changed in each release is in `RELEASE_NOTES.md`.

## License

All files in this repository are MIT licensed. The MIT text is in
`COPYING.MIT`. The layers that the kas configuration checks out have their own
licenses; see each layer.

[support]: https://professional.avermedia.com/support/technical-support
