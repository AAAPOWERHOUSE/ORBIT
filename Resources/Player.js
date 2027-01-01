// Runs in WebKit's isolated client world, in the main frame only.
(() => {
  if (location.origin !== "https://music.youtube.com") return;

  // Prefer structural selectors. Labels are a fallback for alternate layouts.
  const transport = {
    next: '.next-button, #next-button, .ytp-next-button, [aria-label="Next" i], [title="Next" i]',
    previous: '.previous-button, #previous-button, .ytp-prev-button, [aria-label="Previous" i], [title="Previous" i]',
    toggle: '#play-pause-button, .play-pause-button, .ytp-play-button, button[aria-label="Pause" i], button[aria-label="Play" i]',
  };
  const media = () =>
    document.querySelector("video.html5-main-video") || document.querySelector("video, audio");
  const clean = (el) => (el?.textContent || "").trim().replace(/\s+/g, " ");
  const available = (node) =>
    !!node && !node.disabled && node.getAttribute("aria-disabled") !== "true";
  const visible = (node) => node?.isConnected && node.getClientRects().length > 0;
  const isAd = () => !!document.querySelector(".html5-video-player.ad-showing");

  let cachedBar = null;
  function bar() {
    if (visible(cachedBar)) return cachedBar;
    cachedBar =
      document.querySelector("ytmusic-player-bar") ||
      document.querySelector('ytmusic-player-bar-renderer, ytmusic-player-bar-v2, [role="toolbar"][aria-label*="player" i]');
    if (cachedBar) return cachedBar;

    // The new player sometimes exposes a transport group without a named bar.
    for (const next of document.querySelectorAll(transport.next)) {
      if (!visible(next)) continue;
      for (let n = next.parentElement; n && n !== document.body; n = n.parentElement) {
        if (!n.querySelector(transport.previous)) continue;
        if (cachedBar && n.offsetHeight > 220) break;
        cachedBar = n;
        if (n.querySelector('ytmusic-like-button-renderer, #like-button, [aria-label*="like" i]')) break;
      }
      if (cachedBar) break;
    }
    return cachedBar;
  }

  const likeSelector = [
    "#button-shape-like button", "#like-button", "#button-shape-like",
    "like-button-view-model button", "ytmusic-like-button-renderer [aria-pressed]",
    '[title="Like" i]', '[aria-label="Like" i]', '[aria-label^="Like " i]',
    '[aria-label^="Unlike" i]', '[aria-label^="Remove like" i]', '[aria-label^="Undo like" i]',
  ].join(", ");
  let cachedLike = null;
  let likeBar = null;
  function likeButton(player) {
    if (!player) return null;
    if (likeBar === player && visible(cachedLike)) return cachedLike;
    likeBar = player;
    cachedLike = null;
    const roots = [player];
    if (player.shadowRoot) roots.push(player.shadowRoot);
    for (const root of roots) {
      const node = root.querySelector(likeSelector);
      if (node) {
        cachedLike = node.closest("button") || node.querySelector("button") || node;
        break;
      }
      for (const el of root.querySelectorAll("*")) {
        if (el.shadowRoot) roots.push(el.shadowRoot);
      }
    }
    return cachedLike;
  }

  function liked(node) {
    const renderer = node?.closest("ytmusic-like-button-renderer");
    return node?.getAttribute("aria-pressed") === "true" ||
      renderer?.getAttribute("like-status") === "LIKE" ||
      /^(unlike|remove like|undo like)/i.test(node?.getAttribute("aria-label") || "");
  }

  // Prefer a Retina-sized thumbnail over a multi-megapixel original.
  function artwork(images, thumb) {
    const sized = Array.from(images || [])
      .map(({ src, sizes }) => ({ src, width: parseInt(sizes, 10) }))
      .filter(({ src, width }) => src && width > 0)
      .sort((a, b) => a.width - b.width);
    return sized.find((image) => image.width >= 424)?.src || sized.at(-1)?.src ||
      images?.at(-1)?.src || thumb?.currentSrc || thumb?.src || "";
  }

  function snapshot() {
    const v = media();
    if (!v || (!v.currentSrc && !v.src && !v.readyState)) return null;
    const player = bar();
    const info = navigator.mediaSession?.metadata;
    const title = info?.title || clean(player?.querySelector(".title")) ||
      document.title.replace(/ - YouTube Music$/, "");
    const artist = clean(player?.querySelector(".byline a")) || info?.artist ||
      clean(player?.querySelector(".byline")).split(" • ")[0];
    const thumb = player?.querySelector("img.image, .thumbnail-image-wrapper img, img");
    const like = likeButton(player);
    return {
      title, artist, art: artwork(info?.artwork, thumb),
      playing: !v.paused && !v.ended && v.readyState >= 2 && !v.seeking,
      canLike: available(like), liked: liked(like),
      elapsed: v.currentTime || 0, duration: Number.isFinite(v.duration) ? v.duration : 0,
      ad: isAd(),
    };
  }

  function volume(delta) {
    const v = media();
    if (!v || !Number.isFinite(delta)) return null;
    const level = Math.round(Math.min(100, Math.max(0, v.volume * 100 + delta)));
    v.volume = level / 100;
    if (delta > 0 && level > 0) v.muted = false;
    return level;
  }

  // WebKit can resume a paused track when its window becomes visible.
  let cancelGuard = () => {};
  function holdPause() {
    cancelGuard();
    const v = media();
    if (!v || !v.paused) return;
    const src = v.currentSrc;
    const start = v.currentTime;
    const stop = () => {
      if (v.currentSrc !== src || Math.abs(v.currentTime - start) > 2) return cancelGuard();
      if (!v.paused) v.pause();
    };
    const userInput = (event) => {
      if (event.isTrusted) cancelGuard();
    };
    const timeout = setTimeout(() => cancelGuard(), 1800);
    cancelGuard = () => {
      clearTimeout(timeout);
      v.removeEventListener("play", stop);
      v.removeEventListener("playing", stop);
      document.removeEventListener("pointerdown", userInput, true);
      document.removeEventListener("keydown", userInput, true);
      cancelGuard = () => {};
    };
    v.addEventListener("play", stop);
    v.addEventListener("playing", stop);
    document.addEventListener("pointerdown", userInput, true);
    document.addEventListener("keydown", userInput, true);
  }

  function control(action, value, artist) {
    cancelGuard();
    const v = media();
    if (!v) return false;
    const player = bar();
    if (action === "like" || action === "unlike") {
      const target = likeButton(player);
      const current = snapshot();
      if (!available(target) || current?.title !== value || current.artist !== artist || current.ad) return false;
      if (liked(target) !== (action === "like")) target.click();
    } else if (action === "toggle") {
      const toggle = player?.querySelector(transport.toggle);
      if (available(toggle)) toggle.click();
      else if (v.paused) v.play().catch(() => signal({ target: v, type: "error" }));
      else v.pause();
    } else if (action === "seek") {
      if (!Number.isFinite(v.duration) || !Number.isFinite(value) || isAd()) return false;
      v.currentTime = Math.max(0, Math.min(value, v.duration));
    } else if (action === "next" || action === "previous") {
      const target = player?.querySelector(transport[action]);
      if (!available(target) || isAd()) return false;
      target.click();
    } else {
      return false;
    }
    return true;
  }

  globalThis.orbit = { snapshot, control, holdPause, bar, volume };

  // Recheck once after transitions, including a media element being replaced
  // during a skip. No timer runs continuously while paused or hidden.
  let settle;
  function signal(event) {
    if (event.target !== media() && event.type !== "emptied") return;
    const notify = () => window.webkit?.messageHandlers?.orbitState?.postMessage(event.type);
    notify();
    clearTimeout(settle);
    settle = setTimeout(notify, 350);
  }
  for (const type of [
    "loadstart", "loadedmetadata", "loadeddata", "canplay", "play", "playing",
    "pause", "waiting", "ended", "emptied", "seeked", "durationchange", "error",
  ]) {
    document.addEventListener(type, signal, true);
  }
})();
