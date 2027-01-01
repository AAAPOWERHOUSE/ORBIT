<h1 align="center">ORBIT</h1>
<p align="center">A compact YouTube Music player for the macOS menu bar.</p>

<p align="center">
  <img src="Screenshots/orbit-grid.png" width="778" alt="Orbit in Frosted Light, Cosmic Purple, Obsidian Dark and Earthly Green, playing Dead Can Dance, Roy Markson, Kessoncoda and Thomas Asselman">
</p>

Click the waveform to show or hide Orbit. Click the cover or press **Space** to play or pause. Use the side buttons to skip, drag the timeline to seek, or scroll over the cover or waveform to change playback volume.

Click the magnifying glass, type a song or paste a YouTube Music watch link, then press **Return**. **Esc** closes search or hides the mini player. Pin Orbit to keep it on top. Click the arrows, track title or artist to open the full player.

Right-click the waveform for three controls.

| Control | What it does |
| --- | --- |
| Like Song / Unlike Song | Add or remove a like on the current song. Sign in to save likes. |
| Color Scheme | Choose Cosmic Purple, Earthly Green, Obsidian Dark or Frosted Light. |
| Quit | Stop playback and exit Orbit. |

Orbit registers no global shortcuts. If you want a key to show the mini player, create an **Open App** action for Orbit in Apple’s Shortcuts app and assign a keyboard shortcut. The shortcut does not focus search.

## Get started

You need **macOS 14 or later** and Xcode 15 or newer, or the corresponding Command Line Tools for Xcode. If you need the tools, run `xcode-select --install` and finish the installer first.

Run this in Terminal to clone, build and open Orbit in one command.

```sh
git clone https://github.com/AAAPOWERHOUSE/ORBIT.git && cd ORBIT && bash build.sh --open
```

Already have the source? Run `bash build.sh --open` from the project folder. Look for the waveform in the menu bar. To keep Orbit in Applications, quit it from the waveform menu, then drag `build/Orbit.app` into Applications and open it there.

### Signing and Gatekeeper

Swift Package Manager builds Orbit on your Mac using Apple frameworks. The script creates the app bundle, enables the hardened runtime and applies a local ad hoc signature. No paid Apple account is needed. This source release is not notarized or App Sandbox–enabled. If macOS flags a downloaded copy, build from source and consult [Apple’s app security guide](https://support.apple.com/en-us/102445).

## How it works

Orbit uses SwiftUI and AppKit for the mini player and WebKit for YouTube Music. The wireframe toroid pulses during playback and stops when paused or hidden. Both the toroid and the menu bar waveform respect Reduce Motion. Orbit reads playback events without recording audio and checks the playback position only while the mini player is visible and playing.

Orbit keeps its WebKit session separate from Safari. If a sign-in redirect needs a new domain, check the address before continuing. Approve only a provider you recognize. YouTube Music handles sign-in, playback, subscriptions and ads. Changes to the site can affect controls and artwork. For release artwork, try the artist’s **Top songs** list.

## Run the checks

From a logged-in macOS desktop, run these commands in Terminal.

```sh
bash build.sh --test
build/OrbitChecks.app/Contents/MacOS/Orbit --exit-after-tests
```

The separate checks app tests the menu, repeated clicks, search URLs, sign-in filtering, themes, artwork, animation recovery and simulated playback controls. It prints a summary and exits with a nonzero status on failure. Omit `--exit-after-tests` to keep the test window open. The normal build excludes this test code.

## License

Orbit’s source code is available under the [MIT License](LICENSE). Orbit is an unofficial client, independent of and unaffiliated with Google or YouTube. Trademarks and cover artwork belong to their respective owners.
