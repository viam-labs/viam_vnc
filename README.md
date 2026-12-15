# Viam VNC

A VNC app to connect to Viam machines.


## Releasing

A release has three sets of files:

| Platform | File | Built by |
|----------|------|----------|
| Windows | `viamvnc-windows-x64.zip` (signed installer) | GitHub workflow `Build`, on a Windows runner, when the release is published |
| Linux | `viam-vnc_<VERSION>-<RELEASE>_amd64.deb`, `viam_vnc-<VERSION>-<RELEASE>.x86_64.rpm` | GitHub workflow `Release Linux packages`, when the release is published |
| macOS | `viamvnc-macos-arm64.zip` (signed, notarized app) | `make local_release_macos` on a provisioned Mac |

Publishing a release on GitHub builds the Windows and Linux files and attaches
them to the release, so you can release from any machine with
[`gh`](https://cli.github.com/) logged in to this repo. Flutter can't
cross-compile, so the macOS app has to be built on a Mac.

### 1. Bump the version

Set the same version in all three places:

- `version:` in `pubspec.yaml`, also incrementing the build number after the `+` (for example `0.2.0+9` → `0.2.1+10`)
- `#define MyAppVersion` in `windows_setup.iss`
- `VERSION` in the `Makefile`. Reset `RELEASE` to `0` for a new version.

Run `flutter run -d <PLATFORM>`, where `<PLATFORM>` is `linux`, `windows` or
`macos`, depending on your OS. Click the gear icon and check that it shows the
new version.

Commit and push to `main`.

### 2. Test the Windows installer (optional)

You don't need to build the Windows installer yourself for a release. When you
publish the release in step 5, the workflow `Build` builds and signs it, zips
it, and attaches `viamvnc-windows-x64.zip` to the release.

To try the installer before releasing, run the workflow without a tag:

```bash
gh workflow run build.yaml --ref main
gh run watch "$(gh run list --workflow build.yaml --limit 1 --json databaseId -q '.[0].databaseId')" --exit-status
mkdir -p releases && cd releases
gh run download "$(gh run list --workflow build.yaml --limit 1 --json databaseId -q '.[0].databaseId')"
cd ..
```

The signed installer lands in `releases/viamvnc-windows-x64/viamvnc-windows-x64.exe`.

### 3. Build the Linux packages

You don't need to build these yourself for a release. When you publish the
release in step 5, the workflow `Release Linux packages` builds the `.deb` and
`.rpm` on Ubuntu 22.04 and attaches them. It uses that old Ubuntu so the app
links against an older glibc and also runs on older distributions, such as
Debian 12.

To build and test the packages on your own Linux machine first, install the
build tools.

On Fedora:

```bash
sudo dnf install clang cmake ninja-build pkgconf-pkg-config gtk3-devel \
  xz-devel pulseaudio-libs-devel patchelf rpm-build dpkg
```

On Debian or Ubuntu:

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev \
  liblzma-dev libstdc++-12-dev libpulse-dev patchelf rpm
```

Then build both packages:

```bash
make release_linux
```

This runs `flutter build linux --release`, stages the app under `/opt/viam_vnc`,
and writes the packages to `releases/`:

- `viam-vnc_<VERSION>-<RELEASE>_amd64.deb`
- `viam_vnc-<VERSION>-<RELEASE>.<dist>.x86_64.rpm`. `<dist>` is your distribution's tag, such as `fc45`.

To build only one of them, run `make package_deb` or `make package_rpm`.
Install one to try it with `sudo apt install ./releases/<file>.deb` or
`sudo dnf install ./releases/<file>.rpm`.

Packages built locally link against your machine's glibc, so they may not run
on older distributions. Attach the ones the workflow builds to the release, not
these.

### 4. Build the macOS app (needs a Mac)

This needs a Mac with Xcode, the Apple Developer ID signing certificate, and a
`notarytool-password` keychain profile. If you don't have one, ask someone who
does to run this step, or publish without the macOS file and add it later.

```bash
make local_release_macos
cd releases && ditto -c -k --keepParent "Viam VNC.app" viamvnc-macos-arm64.zip
```

### 5. Create and publish the release

`<VERSION>` is the `VERSION` from the `Makefile`. Without a macOS app,
create and publish the release in one command:

```bash
gh release create v<VERSION> --target main --title v<VERSION> --generate-notes
```

If you built the macOS app, instead create the release as a draft, attach the
app, then publish it:

```bash
gh release create v<VERSION> --target main --title v<VERSION> --generate-notes --draft
gh release upload v<VERSION> releases/viamvnc-macos-arm64.zip
gh release edit v<VERSION> --draft=false
```

Publishing starts two workflows, which attach their files to the release in a
few minutes:

- `Build` attaches `viamvnc-windows-x64.zip`. It fails if the release tag isn't `v` plus the version in both the `Makefile` and `windows_setup.iss`.
- `Release Linux packages` attaches the `.deb` and `.rpm`. It fails if the release tag isn't `v` plus the `VERSION` in the `Makefile`.

Watch them with `gh run list --limit 3`.

### Adding or rebuilding files after publishing

- Upload a file to a published release with `gh release upload v<VERSION> <file>`. Add `--clobber` to replace a file with the same name.
- Rebuild the Windows zip with `gh workflow run build.yaml -f tag=v<VERSION>`.
- Rebuild the Linux packages with `gh workflow run release-linux.yaml -f tag=v<VERSION>`.
