// Bridges between the Jaspr page, mermaid.js and Pele (CDN) and the embedded
// Flutter build of mermaid dart.
let mermaidPromise;
let pelePromise;
let elkLoaderPromise;

// Network-first service worker so a returning visitor never runs a stale
// cached build (the bundles have stable filenames). Registered relative to
// this module, so it scopes correctly under a project-pages subpath too.
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register(new URL('sw.js', import.meta.url))
    .catch((e) => console.warn('service worker registration failed:', e));
}

// The standalone ELK page renders Dart layouts and stored SVG references.
async function loadMermaid() {
  const { default: mermaid } = await import('https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs');
  mermaid.initialize({ startOnLoad: false, theme: 'default' });
  return mermaid;
}

let seq = 0;

window.renderMermaidJs = async (el, source) => {
  try {
    const mermaid = await (mermaidPromise ??= loadMermaid());
    if (/\belk\b/i.test(source)) {
      elkLoaderPromise ??= import('https://cdn.jsdelivr.net/npm/@mermaid-js/layout-elk@0/dist/mermaid-layout-elk.esm.min.mjs')
        .then((elk) => mermaid.registerLayoutLoaders(elk.default ?? elk));
      await elkLoaderPromise;
    }
    const { svg } = await mermaid.render(`mmdjs${++seq}`, source);
    el.innerHTML = svg;
  } catch (e) {
    el.innerHTML = `<pre style="color:#b00020;white-space:pre-wrap">${String(e)}</pre>`;
    // mermaid.render leaves a dangling error element behind on failure.
    document.getElementById(`dmmdjs${seq}`)?.remove();
  }
};

let peleSeq = 0;

window.renderPele = async (el, source) => {
  const seq = ++peleSeq;
  try {
    const lib = await (pelePromise ??= import('https://cdn.jsdelivr.net/npm/pele@1.6.0/dist/pele.js'));
    if (seq !== peleSeq) return;
    el.innerHTML = lib.render(source).svg;
  } catch (e) {
    el.innerHTML = `<pre style="color:#b00020;white-space:pre-wrap">${String(e)}</pre>`;
  }
};

// The Flutter view itself is mounted by jaspr_flutter_embed (FlutterEmbedView).
// We only feed it source: __mermaidDartInitialSource is read by the embed at
// boot, and render() (published by the embed once booted) pushes live edits.
window.__mermaidDartInitialSource = '';

window.updateMermaidDart = (source) => {
  window.__mermaidDartInitialSource = source;
  window.mermaidDartEmbed?.render(source);
};

// Promotes the embedded Flutter pane to a full-page overlay. An in-Flutter
// dialog is clipped to the (small) embedded view, so the host does this on the
// page: toggle a CSS class on the pane and add a DOM close button + Esc.
window.mermaidDartToggleFullscreen = () => {
  const pane = document.getElementById('pane-mermaid-dart');
  if (!pane) return;
  const on = pane.classList.toggle('mermaid-fullscreen');
  let close = document.getElementById('mermaid-fs-close');
  if (on) {
    if (!close) {
      close = document.createElement('button');
      close.id = 'mermaid-fs-close';
      close.type = 'button';
      close.textContent = '✕ Close';
      close.addEventListener('click', () => window.mermaidDartToggleFullscreen());
      document.body.appendChild(close);
    }
    window.__mermaidFsEsc = (e) => {
      if (e.key === 'Escape') window.mermaidDartToggleFullscreen();
    };
    document.addEventListener('keydown', window.__mermaidFsEsc);
  } else {
    close?.remove();
    if (window.__mermaidFsEsc) {
      document.removeEventListener('keydown', window.__mermaidFsEsc);
      window.__mermaidFsEsc = null;
    }
  }
};

// The bridge functions exist from here on. The page may render before this
// module has finished loading its imports, so it waits for this signal.
window.__mermaidBridgeReady = true;
window.dispatchEvent(new Event('mermaid-bridge-ready'));
