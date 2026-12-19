# PortEmber

**Which app owns port 3000? Is that local model busy? Why did the fans just kick in?** Check all three from the macOS menu bar.

[**Download PortEmber for Mac ↓**](https://github.com/pashakalachev/PortEmber/releases/latest/download/PortEmber.dmg) · [Release notes and checksum](https://github.com/pashakalachev/PortEmber/releases/latest) · [User guide](docs/guide.md)

macOS 14 or later · Apple silicon and Intel · Free under the [MIT license](LICENSE)

## Install

1. Open **PortEmber.dmg** and drag **PortEmber** onto **Applications**.
2. Launch it from Applications. Click the server rack in your menu bar.
3. To start automatically, click the gear and turn on **Open at Login**.

For signing information and first-launch help, see the [release notes](https://github.com/pashakalachev/PortEmber/releases/latest). You can also [build locally](#build-from-source).

## Activity and Servers

<p align="center">
  <img src="docs/activity.png" alt="Activity identifies a model doing GPU work as a likely contributor to a fan increase" width="47%">
  <img src="docs/servers.png" alt="Servers shows projects, TCP ports, CPU bars and resident memory" width="47%">
</p>

**Activity** shows CPU, GPU, fan RPM and the processes doing the work. A local model can be loaded in memory while idle. PortEmber distinguishes mapped weights from recent CPU or GPU work for supported runtimes.

**Servers** groups listening TCP ports by process. Filter by development tools or apps. Press **⌘F** to search by name, project, PID or port. The menu bar count tracks processes, so one server with three ports counts once.

## Inspect a process or look back in time

<p align="center">
  <img src="docs/details.png" alt="Expanded server with its project folder, listening address and Stop process control" width="47%">
  <img src="docs/recent.png" alt="Recent shows a fan increase, likely contributor, CPU peaks and system events" width="47%">
  <br><em>All four screenshots use sample data.</em>
</p>

Expand a server to open its folder, copy an address or request a graceful stop. **Stop process** sends SIGTERM to the entire process after confirmation. Unsaved work can be lost and all its ports may close.

**Recent** keeps ten minutes of fan increases, CPU peaks and system events in memory. When a fan speeds up, PortEmber looks back one minute for likely contributors. The estimate can catch a job that already ended. Fan and GPU readings depend on hardware and macOS support. PortEmber never adjusts fan speeds.

### Read the meters

| Green | Yellow | Red |
| --- | --- | --- |
| Below 40% | 40% to under 80% | 80% and up |

One full process bar equals one logical CPU core. The number can exceed 100%. The top CPU meters use the whole Mac’s capacity. Names keep a consistent color by process family. [More about measurements and model detection](docs/guide.md)

## Privacy

PortEmber samples locally with macOS APIs and `ps`. It reads selected launch options to identify tools and models. It makes no requests to model servers, stores no full command lines and sends no telemetry. Quitting clears the activity history. No account, administrator helper or third-party dependencies are required.

## Build from source

Use a recent Xcode or Xcode Command Line Tools installation on macOS.

```sh
git clone https://github.com/pashakalachev/PortEmber.git
cd PortEmber
./build.sh
open .build/PortEmber.app
```

The local build is ad hoc signed. Move the app to Applications before enabling Open at Login. Run `./test.sh` for the process and workload tests. They start a temporary loopback listener and CPU worker and terminate only those test processes.

Run `./package.sh` to build a universal disk image in `.build/release/`. To sign it for distribution, set `SIGN_IDENTITY` to your own Developer ID Application identity. Set `NOTARY_PROFILE` to an existing Keychain profile to submit and staple the disk image. Keep credentials out of the repository.

## Contributing

[Open an issue](https://github.com/pashakalachev/PortEmber/issues) with the macOS version, Mac model and steps to reproduce. Redact personal project names, paths and addresses from screenshots. Pull requests are welcome.
