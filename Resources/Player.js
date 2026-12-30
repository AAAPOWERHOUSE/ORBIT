// Runs in WebKit's isolated client world, in the main frame only.
(() => {
  if (location.origin !== 'https://music.youtube.com') return;
  // Some YouTube Music layouts use a toolbar, others only expose a
  // transport group. Scope every action to the group for the current song.
  let cachedBar=null;
  function bar() {
    if (cachedBar?.isConnected && cachedBar.getClientRects().length) return cachedBar;
    const standard=document.querySelector('ytmusic-player-bar') ||
      document.querySelector('ytmusic-player-bar-renderer,ytmusic-player-bar-v2,[role="toolbar"][aria-label*="player" i]');
    if (standard) return cachedBar=standard;
    const ahead='[aria-label="Next" i],[title="Next" i],.next-button';
    const back='[aria-label="Previous" i],[title="Previous" i],.previous-button';
    for (const next of document.querySelectorAll(ahead)) {
      if (!next.getClientRects().length) continue;
      let group=null;
      for (let n=next.parentElement;n && n!==document.body;n=n.parentElement) {
        if (!n.querySelector(back)) continue;
        if (!group) group=n;
        if (n.offsetHeight>220) break;
        group=n;
        if (n.querySelector('[aria-label*="like" i],ytmusic-like-button-renderer')) break;
      }
      if (group) return cachedBar=group;
    }
    return null;
  }
  const media = () => document.querySelector('video.html5-main-video') ||
                            document.querySelector('video, audio');
  const clean = el => (el?.textContent || '').trim().replace(/\s+/g,' ');
  let cachedLike=null;
  function likeButton(p) {
    if (!p) return null;
    if (cachedLike?.isConnected && cachedLike.getClientRects().length) return cachedLike;
    const direct='#button-shape-like button, #like-button, #button-shape-like, like-button-view-model button, ytmusic-like-button-renderer [aria-pressed], [title="Like" i], [aria-label="Like" i], [aria-label^="Like this " i], [aria-label^="Like along " i], [aria-label^="Unlike" i], [aria-label^="Remove like" i], [aria-label^="Undo like" i]';
    const roots=[p];
    if (p.shadowRoot) roots.push(p.shadowRoot);
    for (const root of roots) {
      const node=root.querySelector(direct);
      if (node) return cachedLike=node.closest('button') || node.querySelector('button') || node;
      for (const el of root.querySelectorAll?.('*') || []) {
        if (el.shadowRoot) roots.push(el.shadowRoot);
        const label=el.getAttribute('aria-label') || el.getAttribute('title') || '';
        if (/^(like( |$)|unlike|remove like|undo like)/i.test(label.trim())) return cachedLike=el;
      }
    }
    return null;
  }
  function liked(node) {
    const renderer=node?.closest('ytmusic-like-button-renderer');
    return node?.getAttribute('aria-pressed')==='true' || renderer?.getAttribute('like-status')==='LIKE' ||
           /^(unlike|remove like|undo like)/i.test(node?.getAttribute('aria-label') || '');
  }
  function snapshot() {
    const v = media(), p = bar(), info = navigator.mediaSession?.metadata;
    if (!v || (!v.currentSrc && !v.src && !v.readyState)) return null;
    const title = info?.title || clean(p?.querySelector('.title')) ||
      document.title.replace(/ - YouTube Music$/, '');
    const artist = clean(p?.querySelector('.byline a')) || info?.artist ||
      clean(p?.querySelector('.byline')).split(' • ')[0];
    const thumb = p?.querySelector('img.image, .thumbnail-image-wrapper img, img');
    const images = Array.from(info?.artwork || []);
    const art = images.at(-1)?.src || thumb?.currentSrc || thumb?.src || '';
    const like=likeButton(p);
    return {
      title, artist, art, playing: !v.paused && !v.ended && v.readyState>=2 && !v.seeking,
      canLike:!!like && !like.disabled && like.getAttribute('aria-disabled')!=='true', liked:liked(like),
      elapsed: v.currentTime || 0, duration: Number.isFinite(v.duration) ? v.duration : 0,
      ad: !!document.querySelector('.html5-video-player.ad-showing')
    };
  }
  // WebKit can resume a hidden player when its window becomes visible.
  // Protect only this track and only until the next deliberate interaction.
  let cancelGuard = () => {};
  function holdPause() {
    cancelGuard();
    const v = media();
    if (!v || !v.paused) return;
    const src = v.currentSrc, start = v.currentTime;
    const stop = () => {
      if (v.currentSrc !== src || Math.abs(v.currentTime-start)>2) return cancelGuard();
      if (!v.paused) v.pause();
    };
    const userInput = event => { if (event.isTrusted) cancelGuard(); };
    const timeout = setTimeout(() => cancelGuard(), 1800);
    cancelGuard = () => {
      clearTimeout(timeout);
      v.removeEventListener('play',stop);
      v.removeEventListener('playing',stop);
      document.removeEventListener('pointerdown',userInput,true);
      document.removeEventListener('keydown',userInput,true);
      cancelGuard = () => {};
    };
    v.addEventListener('play',stop);
    v.addEventListener('playing',stop);
    document.addEventListener('pointerdown',userInput,true);
    document.addEventListener('keydown',userInput,true);
  }
  function control(action, value) {
    cancelGuard();
    const v = media(), p = bar();
    if (!v) return false;
    if (action === 'like' || action === 'unlike') {
      const target=likeButton(p);
      if (!target || target.disabled || target.getAttribute('aria-disabled')==='true' ||
          snapshot()?.title !== value ||
          document.querySelector('.html5-video-player.ad-showing')) return false;
      if (liked(target)!==(action==='like')) target.click();
    } else if (action === 'toggle') {
      // Keep Music's transport state in sync when switching windows.
      const toggle = p?.querySelector('#play-pause-button, .play-pause-button, button[aria-label="Pause"], button[aria-label="Play"]');
      if (toggle && !toggle.disabled) toggle.click();
      else if (v.paused) v.play().catch(() => {});
      else v.pause();
    } else if (action === 'seek') {
      if (!Number.isFinite(v.duration)) return false;
      v.currentTime = Math.max(0,Math.min(value,v.duration));
    } else if (action === 'next' || action === 'previous') {
      const selector = action === 'next' ? '.next-button, #next-button, [aria-label="Next" i]' :
                                          '.previous-button, #previous-button, [aria-label="Previous" i]';
      const target = p?.querySelector(selector);
      if (!target || target.disabled || target.getAttribute('aria-disabled') === 'true') return false;
      target.click();
    } else return false;
    return true;
  }
  globalThis.orbit = { snapshot, control, holdPause, bar };
  // Native views subscribe to transitions. No idle page polling or audio taps.
  function signal(event) {
    if (event.target !== media()) return;
    window.webkit?.messageHandlers?.orbitState?.postMessage(event.type);
  }
  for (const type of ['loadedmetadata','canplay','playing','pause','waiting','ended','emptied','seeked','durationchange','error']) {
    document.addEventListener(type, signal, true);
  }
})();
