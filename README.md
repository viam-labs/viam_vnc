# Viam VNC

A VNC app to connect to Viam machines.

- [How to prepare a version](#how-to-prepare-a-version)
- [How to build and test locally](#how-to-build-and-test-locally)
- [How to package](#how-to-package)
- [How to tag and publish a release](#how-to-tag-and-publish-a-release)

## How to prepare a version

Set the same version in all three places:

- `version:` in `pubspec.yaml`, for example `0.2.0`
- `#define MyAppVersion` in `windows_setup.iss`
- `VERSION` in the `Makefile`. Reset `RELEASE` to `0` for a new version, or increment it to repackage the same version.

Build and run the app on your platform (see below), click the gear icon, and
check that it shows the new version. Then commit and push to `main`.

## How to build and test locally

Flutter can't cross-compile, so you can only build the app for the platform
you're on.

On every platform you need:

- [Flutter](https://docs.flutter.dev/get-started/install), stable channel
- The [Viam CLI](https://docs.viam.com/dev/tools/cli/), logged in with `viam login`. The app uses it to get an access token.

### Linux

Install the build tools.

On Fedora:

```bash
sudo dnf install clang cmake ninja-build pkgconf-pkg-config gtk3-devel \
  xz-devel pulseaudio-libs-devel
```

On Debian or Ubuntu:

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev \
  liblzma-dev libstdc++-12-dev libpulse-dev
```

To connect to a machine, the app needs [RustDesk](https://rustdesk.com/)
installed at `/usr/bin/rustdesk`. Install it from RustDesk's `.deb` or `.rpm`.

Run the app with `flutter run -d linux`, or build it with `make build_linux`.
The build lands in `build/linux/x64/release/bundle/`.

### Windows

Install:

- Visual Studio with the "Desktop development with C++" workload
- [Go](https://go.dev/dl/) and GNU `make`, to build the hosts updater

The app bundles two programs from `assets/exe/`, which aren't in the repo:

- `hosts_updater.exe`. `make build_windows` builds it from `tools/hosts_updater` and copies it there.
- `rustdesk.exe`. Download the Windows RustDesk client from [RustDesk's releases](https://github.com/rustdesk/rustdesk/releases) and save it as `assets/exe/rustdesk.exe`.

Then build with `make build_windows`, or run with `flutter run -d windows`. The
build lands in `build\windows\x64\runner\Release\`.

### macOS

Install Xcode.

The app bundles RustDesk from `assets/macos/RustDesk.zip`, which isn't in the
repo. Download the macOS RustDesk client from
[RustDesk's releases](https://github.com/rustdesk/rustdesk/releases), and zip
`RustDesk.app` into `assets/macos/RustDesk.zip`.

Then build with `make build_macos`, or run with `flutter run -d macos`.

## How to package

A release has these files:

| Platform | File | Package with |
|----------|------|--------------|
| Linux | `viam-vnc_<VERSION>-<RELEASE>_amd64.deb` | `make package_deb` |
| Linux | `viam_vnc-<VERSION>-<RELEASE>.x86_64.rpm` | `make package_rpm` |
| Windows | `viamvnc-windows-x64.zip`, a signed installer | `make local_release_windows`, or the `Build` workflow |
| macOS | `viamvnc-macos-arm64.zip`, a signed and notarized app | `make local_release_macos` |

For a release, GitHub builds the Linux and Windows files for you (see
[How to tag and publish a release](#how-to-tag-and-publish-a-release)). Package
them locally to test an installer before you release.

### Linux packages

Besides the build tools above, install the packaging tools: `patchelf`,
`rpm-build` and `dpkg` on Fedora, or `patchelf` and `rpm` on Debian or Ubuntu.
Then run:

```bash
make release_linux
```

This builds the app, stages it under `/opt/viam_vnc`, and writes both packages
to `releases/`. On Fedora the `.rpm` name also has your distribution's tag, such
as `fc45`. To build only one, run `make package_deb` or `make package_rpm`.

Try one with `sudo apt install ./releases/<file>.deb` or
`sudo dnf install ./releases/<file>.rpm`.

Packages built locally link against your machine's glibc, so they may not run
on older distributions. Don't attach them to a release; the release workflow
builds them on Ubuntu 22.04 so they also run on distributions as old as Debian 12.

### Windows installer

`make local_release_windows` builds the app, compiles the installer with
[Inno Setup 6](https://jrsoftware.org/isinfo.php), and signs it with the code
signing key in Google Cloud. It needs Inno Setup, Java, and `gcloud` logged in
with access to the signing key.

Without those, build a signed test installer on GitHub instead. Run the `Build`
workflow without a tag, then download the result:

```bash
gh workflow run build.yaml --ref main
run=$(gh run list --workflow build.yaml --limit 1 --json databaseId -q '.[0].databaseId')
gh run watch "$run" --exit-status
gh run download "$run" --dir releases
```

The installer lands in `releases/viamvnc-windows-x64/viamvnc-windows-x64.exe`.

### macOS app

This needs a Mac with Xcode, the Apple Developer ID signing certificate, and a
`notarytool-password` keychain profile.

```bash
make local_release_macos
cd releases && ditto -c -k --keepParent "Viam VNC.app" viamvnc-macos-arm64.zip
```

## How to tag and publish a release

Publish the release from any machine with [`gh`](https://cli.github.com/)
logged in to this repo. `<VERSION>` is the `VERSION` from the `Makefile`.

```bash
gh release create v<VERSION> --target main --title v<VERSION> --generate-notes
```

This creates the tag `v<VERSION>` on `main` and publishes the release.
Publishing starts two workflows, which build the files and attach them to the
release in a few minutes:

| Workflow | File | Runs on |
|----------|------|---------|
| `Build` (`.github/workflows/build.yaml`) | `viamvnc-windows-x64.zip` | Windows |
| `Release Linux packages` (`.github/workflows/release-linux.yaml`) | `.deb` and `.rpm` | Ubuntu 22.04 |

Each one fails if the tag doesn't match the version you set in
[How to prepare a version](#how-to-prepare-a-version): `Build` checks the
`Makefile` and `windows_setup.iss`, and `Release Linux packages` checks the
`Makefile`. Watch them with `gh run list --limit 3`.

No workflow builds the macOS app. If you packaged it, attach it yourself:

```bash
gh release upload v<VERSION> releases/viamvnc-macos-arm64.zip
```

### Rebuilding files for a published release

Run a workflow by hand with the release tag. It replaces the file on the
release:

```bash
gh workflow run build.yaml -f tag=v<VERSION>            # Windows zip
gh workflow run release-linux.yaml -f tag=v<VERSION>    # .deb and .rpm
```

To replace any other file, use `gh release upload v<VERSION> <file> --clobber`.
