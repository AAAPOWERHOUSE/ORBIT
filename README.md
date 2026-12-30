<h1 align="center">ORBIT</h1>
<p align="center">A compact YouTube Music player for the macOS menu bar.</p>

<p align="center">
  <img src="Screenshots/cosmic-purple.png" width="365" height="365" alt="Cosmic Purple playing Rain Head by Twin Mill">
  <img src="Screenshots/earthly-green.png" width="365" height="365" alt="Earthly Green playing deadwire by Bodyweb">
  <br>
  <img src="Screenshots/obsidian-dark.png" width="365" height="365" alt="Obsidian Dark playing Blurry Creatures by If These Trees Could Talk">
  <img src="Screenshots/frosted-light.png" width="365" height="365" alt="Frosted Light playing Chalk by Split Chain">
</p>

Click the waveform to bring up the mini player. Click the cover to pause, tap either side to skip, or select the song or artist to open its page. Pin the player above your work or tuck it back into the menu bar while the music keeps playing.

## Get started

You need **macOS 14 or later** and Xcode 15 or newer, or the corresponding Command Line Tools for Xcode. If you need the tools, run `xcode-select --install` and finish the installer first.

Run this in Terminal to clone, build and open Orbit in one command.

```sh
git clone https://github.com/AAAPOWERHOUSE/ORBIT.git && cd ORBIT && bash build.sh --open
```

Already have the source? Run `bash build.sh --open` from the project folder. Look for the waveform in the menu bar. To keep Orbit in Applications, quit it from the waveform menu, then drag `build/Orbit.app` into Applications and open it there.

### Signing and Gatekeeper

This is a source-only release. Swift Package Manager builds the app on your Mac using Apple frameworks. The script generates the icons, assembles the bundle and applies a local ad hoc signature. No paid Apple account is needed. Orbit is not notarized. If macOS flags a copy from elsewhere, build from this source and consult [Apple’s app security guide](https://support.apple.com/en-us/102445).

## Listening

- Press **⌥ Space** from any app, type a song or paste a YouTube Music watch link, then press **Return**. Orbit tries **⌘⇧M** if the first shortcut is taken. **⌘F** opens search with the mini player focused.
- Scroll over the waveform or artwork to change playback volume. Drag the progress bar to seek.
- Use the diagonal arrows or **⌘B** for the full web player. **⌘M** returns to the mini player. **Space** toggles playback when the mini player has focus and search is closed.
- For release artwork, choose the recording from the artist’s **Top songs** list. YouTube Music sometimes opens a music video from search results.

Right-click the waveform for five controls.

| Control | What it does |
| --- | --- |
| Like Song | Toggle the current track’s like. A filled thumb means it’s already liked. Sign in to save likes. |
| Reactive Toroid | Pulse the wireframe behind the artwork during playback. Motion stops when paused or hidden. |
| Color Scheme | Choose Cosmic Purple, Earthly Green, Obsidian Dark or Frosted Light. |
| Audio Output | Switch the Mac’s default audio output for all apps that follow it, or open Sound Settings. |
| Quit | Exit Orbit and stop playback. There’s no keyboard shortcut for Quit. |

## How it works

Orbit uses SwiftUI and AppKit for the mini player and WebKit for YouTube Music. The menu bar waveform follows playback. Both animations respect Reduce Motion and use playback state without recording audio. The mini player polls the playback position only while visible and playing.

Orbit keeps its WebKit session separate from Safari. YouTube Music handles sign-in, playback, subscriptions and ads. Changes to its website can affect controls or artwork. If you report an issue, include your macOS version and the steps to reproduce it. Leave account details and private playlist links out of reports.

To run the built-in checks, quit Orbit and run `bash build.sh --test && open build/OrbitChecks.app`. The isolated test app checks repeated toggles, menu contents, motion and a simulated Like button. Its accessibility window title reports the result.

## License

Orbit’s source code is available under the [MIT License](LICENSE). Orbit is an unofficial client, independent of and unaffiliated with Google or YouTube. Trademarks and cover artwork belong to their respective owners.
