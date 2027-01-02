/// Second injected script, loaded after `Bridge.script`: recognizes media in messages and sends
/// thumbnails, sends files to the open chat, and downloads documents, photos and videos.
/// It makes no network requests: thumbnails come from images already on the page.
enum BridgeMedia {
    static let script = #"""
(function () {
  if (window.__wbMedia) return;

  const post = (m) => {
    try { window.webkit.messageHandlers.bellcote.postMessage(m); } catch (e) {}
  };
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  async function waitFor(fn, timeout) {
    const t0 = Date.now();
    while (Date.now() - t0 < timeout) {
      const v = fn();
      if (v) return v;
      await sleep(100);
    }
    return null;
  }
  // Coalesce refreshes: each one rereads the whole message list, and a burst in a photo-heavy
  // chat locked up the page.
  let refreshTimer = null;
  const refresh = () => {
    if (refreshTimer) return;
    refreshTimer = setTimeout(() => {
      refreshTimer = null;
      try { window.__bellcote && window.__bellcote.refreshMessages(); } catch (e) {}
    }, 150);
  };
  const norm = (s) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  const visible = (el) => {
    if (!el) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  };
  function fire(el) {
    for (const t of ['mousedown', 'mouseup', 'click']) {
      el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window }));
    }
  }

  const outsideQuote = (el) => !el.closest('[data-testid="quoted-message"]');
  const has = (box, sel) => Array.from(box.querySelectorAll(sel)).some(outsideQuote);

  // Emojis are small <img>s; only large images count as media. WhatsApp draws a photo in two
  // layers: a blurred ~72 px data: preview, then the real blob: image on top. Pick the loaded
  // image with the most pixels; until the real one loads, its load event refreshes the messages.
  function bigImage(box) {
    let best = null, bestArea = -1;
    for (const img of box.querySelectorAll('img')) {
      if (!outsideQuote(img)) continue;
      const src = img.getAttribute('src') || '';
      if (!/^(blob:|data:image|https?:)/.test(src)) continue;
      const r = img.getBoundingClientRect();
      if (r.width < 56 || r.height < 56) continue;
      const loaded = img.complete && img.naturalWidth > 0;
      if (!loaded) waitLoad(img);
      const area = loaded ? img.naturalWidth * img.naturalHeight : 0;
      if (area > bestArea) { best = img; bestArea = area; }
    }
    return best;
  }

  function labels(box) {
    let out = '';
    for (const el of box.querySelectorAll('[aria-label]')) {
      if (outsideQuote(el)) out += ' ' + el.getAttribute('aria-label');
    }
    return norm(out);
  }

  function kindOf(box, hasText) {
    const linkPreview = hasText && !!box.querySelector('a[href^="http"]');
    if (has(box, '[data-icon*="sticker"], [data-testid*="sticker"]') || /sticker|cikartma/.test(labels(box))) return 'sticker';
    // Live (2026-12): a voice note is data-testid="ptt_audio_body", with no audio icon or element.
    if (has(box, '[data-testid="ptt_audio_body"], [data-testid*="audio_body"], [data-icon*="audio"], [data-icon*="ptt"], audio')) return 'audio';
    if (has(box, '[data-icon*="PDF"], [data-icon*="document"], [data-icon^="doc"], [data-testid*="document"]')) return 'document';
    // Live (2026-11): video bubbles are data-testid="video-content" with no data-icon; their icons
    // are <svg><title>ic-videocam-filled</title>.
    if (!linkPreview && (has(box, 'video, [data-testid="video-content"], [data-icon*="video"], [data-icon*="media-play"]') ||
        Array.from(box.querySelectorAll('svg title')).some((t) => outsideQuote(t) && /videocam/.test(t.textContent || '')))) return 'video';
    if (!linkPreview && bigImage(box)) return 'photo';
    return hasText ? '' : 'other';
  }

  const fileLike = /\.[A-Za-z0-9]{1,5}$/;
  function docName(box) {
    for (const el of box.querySelectorAll('[title]')) {
      if (!outsideQuote(el)) continue;
      const t = (el.getAttribute('title') || '').trim();
      if (t.length < 260 && fileLike.test(t)) return t;
    }
    const lines = String(box.innerText || '').split('\n').map((s) => s.trim()).filter(Boolean);
    return lines.find((l) => l.length < 260 && fileLike.test(l) && !/^\d{1,2}[:.]\d{2}$/.test(l)) || '';
  }

  function docSize(box) {
    const m = String(box.innerText || '').match(/\d+(?:[.,]\d+)?\s?(?:bytes|bayt|B|kB|KB|MB|GB)\b/i);
    return m ? m[0] : '';
  }

  // Thumbnails are scaled down on a canvas, sent to Swift once, then referenced by key. Sent photos
  // sit on the page at full size (e.g. 12 MP); decoding and encoding them all while reading
  // messages locked the main thread for seconds and froze the popover. So a queue makes them one
  // at a time (img.decode() off the main thread, async toBlob, a pause between), and the first
  // pass returns an empty key.
  const thumbs = new Map(); // image URL → key ('' = failed)
  const queued = new Set();
  const jobs = [];
  let pumping = false;
  const prefix = 't' + Math.random().toString(36).slice(2, 8) + '-';
  let seq = 0;
  function waitLoad(img) {
    if (img.__wbWait) return;
    img.__wbWait = true;
    img.addEventListener('load', refresh, { once: true });
  }
  function thumbFor(img, kind) {
    if (!img) return '';
    if (!img.complete || !img.naturalWidth) { waitLoad(img); return ''; }
    const src = img.currentSrc || img.src;
    const hit = thumbs.get(src);
    if (hit !== undefined) return hit;
    if (!queued.has(src)) {
      queued.add(src);
      jobs.push({ img: img, src: src, kind: kind });
      pump();
    }
    return '';
  }
  async function pump() {
    if (pumping) return;
    pumping = true;
    try {
      while (jobs.length) {
        // Newest request first: the open chat is at the bottom of the screen.
        const job = jobs.pop();
        // After a chat switch the image is gone from the page; skip it (it's requested again if it reappears).
        // A poster (backgroundImage) is a script-made Image that is never on the page: judge the element
        // that carries it instead.
        const onPage = job.img.__wbAnchor ? job.img.__wbAnchor.isConnected : job.img.isConnected;
        if (!onPage) { queued.delete(job.src); continue; }
        let key = '';
        try {
          const data = await encodeThumb(job.img, job.kind);
          if (data) {
            key = prefix + (++seq);
            post({ type: 'thumb', key: key, data: data });
          }
        } catch (e) { key = ''; } // a cross-origin image taints the canvas; show it without a thumbnail
        thumbs.set(job.src, key);
        queued.delete(job.src);
        if (thumbs.size > 300) thumbs.delete(thumbs.keys().next().value);
        refresh();
        await sleep(16);
      }
    } finally {
      pumping = false;
    }
  }
  async function encodeThumb(img, kind) {
    try { if (img.decode) await img.decode(); } catch (e) {}
    if (!img.naturalWidth) return '';
    const max = kind === 'sticker' ? 256 : 720; // sharp on Retina for a 240 pt bubble
    const s = Math.min(1, max / Math.max(img.naturalWidth, img.naturalHeight));
    const c = document.createElement('canvas');
    c.width = Math.max(1, Math.round(img.naturalWidth * s));
    c.height = Math.max(1, Math.round(img.naturalHeight * s));
    const g = c.getContext('2d');
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';
    g.drawImage(img, 0, 0, c.width, c.height);
    const type = kind === 'sticker' ? 'image/png' : 'image/jpeg';
    const blob = await new Promise((res) => c.toBlob(res, type, 0.72));
    if (!blob) return '';
    return await new Promise((res) => {
      const r = new FileReader();
      r.onload = () => res(typeof r.result === 'string' ? r.result : '');
      r.onerror = () => res('');
      r.readAsDataURL(blob);
    });
  }

  // Animated stickers aren't <img>: WhatsApp draws them with lottie as <svg>. The current frame is
  // rasterized to PNG; loading is async, so the first pass returns empty.
  const svgThumbs = new WeakMap(); // svg → key (null = in progress, '' = failed)
  function lottieThumb(box) {
    const svg = Array.from(box.querySelectorAll('[data-testid="lottie-animated-emoji-container"] svg, [data-testid="sticker-container"] svg'))
      .find((el) => {
        if (!outsideQuote(el)) return false;
        const r = el.getBoundingClientRect();
        return r.width >= 56 && r.height >= 56;
      });
    if (!svg) return '';
    const hit = svgThumbs.get(svg);
    if (hit !== undefined) return hit || '';
    svgThumbs.set(svg, null);
    rasterize(svg, 256).then((data) => {
      if (!data) { svgThumbs.set(svg, ''); return; }
      const key = prefix + (++seq);
      post({ type: 'thumb', key: key, data: data });
      svgThumbs.set(svg, key);
      refresh();
    });
    return '';
  }
  async function rasterize(svg, size) {
    try {
      const clone = svg.cloneNode(true);
      clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
      clone.setAttribute('width', String(size));
      clone.setAttribute('height', String(size));
      clone.removeAttribute('style'); // drop the page's transform and size
      const xml = new XMLSerializer().serializeToString(clone);
      const img = new Image();
      await new Promise((res, rej) => {
        img.onload = res; img.onerror = rej;
        img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(xml);
      });
      const c = document.createElement('canvas');
      c.width = size; c.height = size;
      c.getContext('2d').drawImage(img, 0, 0, size, size);
      return c.toDataURL('image/png');
    } catch (e) { return ''; }
  }

  // A video frame or a PDF's first-page preview isn't an <img> but an inline background-image (a
  // blurred data: preview first, then the real blob: image). It's loaded into an Image; on load the
  // messages refresh and thumbFor picks it up. `scope` is the video or document element; elements
  // under 56 px (icons) are skipped.
  const posters = new Map();
  function backgroundImage(scope) {
    if (!scope) return null;
    let best = '', bestEl = null;
    for (const el of [scope, ...scope.querySelectorAll('[style*="background-image"]')]) {
      const m = /url\(["']?((?:blob:|data:image)[^"')]+)["']?\)/.exec((el.style && el.style.backgroundImage) || '');
      if (!m) continue;
      const r = el.getBoundingClientRect();
      if (r.width < 56 || r.height < 56) continue;
      const url = m[1];
      // blob: is the real image; among data: URLs the longest carries the most pixels.
      if (!best || (url.startsWith('blob:') && !best.startsWith('blob:')) ||
          (!best.startsWith('blob:') && !url.startsWith('blob:') && url.length > best.length)) { best = url; bestEl = el; }
    }
    if (!best) return null;
    let img = posters.get(best);
    if (!img) {
      img = new Image();
      img.__wbWait = true;
      img.addEventListener('load', refresh, { once: true });
      img.src = best;
      posters.set(best, img);
      if (posters.size > 100) posters.delete(posters.keys().next().value);
    }
    img.__wbAnchor = bestEl; // the encode queue checks this element is still on the page
    return img;
  }
  const firstOutside = (box, sel) => Array.from(box.querySelectorAll(sel)).find(outsideQuote) || null;
  const posterImage = (box) => backgroundImage(firstOutside(box, '[data-testid="video-content"]'));
  // Live (2026-11): a PDF bubble is data-testid="document-thumb"; its first page is a 330×100
  // background-image (data: blur, then blob:) above the name row. Other files only have a type icon.
  function documentPreview(box) {
    const doc = firstOutside(box, '[data-testid="document-thumb"]');
    return (doc && (bigImage(doc) || backgroundImage(doc))) || bigImage(box);
  }

  // WhatsApp Web doesn't download large (mostly animated) stickers on its own; a download box sits
  // in their place. Press it once; the <img> then arrives.
  function downloadSticker(box) {
    const el = Array.from(box.querySelectorAll('[data-testid="media-state-download"]')).find(outsideQuote);
    if (!el || el.__wbClicked) return;
    el.__wbClicked = true;
    fire(el.closest('button, [role="button"]') || el);
  }

  // Two album shapes (live, 2026-12): the older "image-album" row has no msg-container; the newer
  // "media-album" (e.g. 3 photos sent at once) sits inside a msg-container. Both use grid cells.
  const ALBUM = '[data-testid="image-album"], [data-testid="media-album"]';
  const albumOf = (box) => box.matches(ALBUM) ? box : Array.from(box.querySelectorAll(ALBUM)).find(outsideQuote) || null;
  function describeAlbum(album) {
    const cells = Array.from(album.querySelectorAll('[data-testid="media-album-grid-cell"]')).slice(0, 4);
    const thumbs = cells.map((c) => { const img = bigImage(c); return img ? thumbFor(img, 'photo') : ''; });
    // Count: the "-N" ID suffix (album-<id>-<id>-6), else "N photos" in the label. Not the label's
    // first number: in groups the sender's name or number comes first.
    let count = 0;
    const idEl = album.closest('[data-id]') || (album.closest('[role="row"]') || album).querySelector('[data-id]');
    const idm = idEl && (idEl.getAttribute('data-id') || '').match(/^album-.*-(\d+)$/);
    if (idm) count = parseInt(idm[1], 10);
    for (let el = album; el && !count && el !== document.body; el = el.parentElement) {
      const m = (el.getAttribute('aria-label') || '').match(/(\d+)\s*(?:fotoğraf|foto|resim|medya|photos?|images?|items?|öğe)/i);
      if (m) count = parseInt(m[1], 10);
      if (el.getAttribute('role') === 'row') break;
    }
    if (!count) {
      const over = album.querySelector('[data-testid="media-album-overflow-count-container"]');
      const extra = over ? parseInt((over.innerText || '').replace(/\D/g, ''), 10) || 0 : 0;
      count = cells.length + extra;
    }
    return { mediaKind: 'photo', fileName: '', fileSize: '', thumb: thumbs[0] || '',
             albumThumbs: thumbs, albumCount: count };
  }

  // Live (2026-12): the voice note's seek bar is a role="slider" whose aria-valuetext is "0:00/0:07" and whose
  // aria-valuemax is the length in whole seconds.
  function voiceLength(box) {
    const bar = firstOutside(box, '[role="slider"]');
    if (!bar) return 0;
    const m = /\/\s*(?:(\d+):)?(\d+):(\d{2})\s*$/.exec(bar.getAttribute('aria-valuetext') || '');
    if (m) return (+m[1] || 0) * 3600 + (+m[2]) * 60 + (+m[3]);
    return parseFloat(bar.getAttribute('aria-valuemax')) || 0;
  }

  function describe(box, hasText) {
    const album = albumOf(box);
    if (album) return describeAlbum(album);
    const kind = kindOf(box, hasText);
    if (!kind) return null;
    const out = { mediaKind: kind, fileName: '', fileSize: '', thumb: '' };
    if (kind === 'document') {
      out.fileName = docName(box);
      out.fileSize = docSize(box);
      out.thumb = thumbFor(documentPreview(box), kind); // a PDF's first-page preview, if any
    } else if (kind === 'photo' || kind === 'video' || kind === 'sticker') {
      let img = bigImage(box);
      if (!img && kind === 'video') img = posterImage(box);
      if (!img && kind === 'sticker') img = Array.from(box.querySelectorAll('img')).find(outsideQuote) || null;
      out.thumb = img ? thumbFor(img, kind) : (kind === 'sticker' ? lottieThumb(box) : '');
      if (kind === 'sticker' && !out.thumb) downloadSticker(box);
    } else if (kind === 'audio') {
      out.duration = voiceLength(box);
    }
    return out;
  }

  const uploads = new Map();
  function begin(id, name, type) {
    uploads.set(id, { name: String(name || 'dosya'), type: String(type || ''), parts: [] });
    return true;
  }
  function append(id, b64) {
    const u = uploads.get(id);
    if (!u) return false;
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    u.parts.push(bytes);
    return true;
  }
  function discard(ids) {
    if (!ids) { uploads.clear(); return true; }
    for (const id of ids) uploads.delete(id);
    return true;
  }

  // The composer's bar tells the preview's Send apart from the composer's own (the preview can
  // open inside #main too).
  const composerBox = () =>
    document.querySelector('#main footer div[contenteditable="true"]') ||
    document.querySelector('#main div[contenteditable="true"][role="textbox"]');
  const composerBar = () => {
    const box = composerBox();
    return box ? (box.closest('footer') || box.parentElement) : null;
  };
  const inComposerBar = (el) => {
    const bar = composerBar();
    return bar ? bar.contains(el) : !!el.closest('#main footer');
  };

  // Live (2026-11): the media editor is the data-testid="drawer-middle" drawer. Its Send is an
  // iconless div[role="button"] whose label counts the selected items; the composer's own Send
  // <button> is always there too.
  const sendSelectors =
    '[role="button"][aria-label*="gönder" i], button[aria-label*="gönder" i], ' +
    '[role="button"][aria-label^="Send" i], button[aria-label^="Send" i], ' +
    '[data-icon="send"], [data-icon="wds-ic-send-filled"], [data-icon*="ic-send"]';
  function previewSend() {
    for (const el of document.querySelectorAll(sendSelectors)) {
      if (inComposerBar(el) || !visible(el)) continue;
      return el.closest('button, [role="button"]') || el;
    }
    return null;
  }
  // Live: the editor's Close ignores synthetic clicks, but removing the last attachment closes the
  // drawer. There is one remove button per attachment.
  async function closePreview() {
    const removers = () => Array.from(document.querySelectorAll(
      '[data-testid="drawer-middle"] [aria-label="Dosya ekini kaldır"], ' +
      '[data-testid="drawer-middle"] [aria-label^="Remove" i]')).filter(visible);
    for (let i = 0; i < 40 && previewSend(); i++) {
      const rm = removers()[0];
      if (!rm) break;
      press(rm.closest('button, [role="button"]') || rm);
      await sleep(250);
    }
    if (!previewSend()) return true;
    const x = Array.from(document.querySelectorAll(
      '[data-testid="drawer-middle"] [aria-label="Kapat"], [data-testid="drawer-middle"] [aria-label="Close"]'))
      .find(visible);
    if (x) press(x);
    return !!(await waitFor(() => !previewSend(), 1500));
  }

  function press(el) {
    for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
      const Ctor = t.startsWith('pointer') && window.PointerEvent ? PointerEvent : MouseEvent;
      el.dispatchEvent(new Ctor(t, { bubbles: true, cancelable: true, view: window, button: 0 }));
    }
  }

  // WhatsApp's own Attach menu comes first. Live: its menu item creates an <input type="file"> and calls
  // input.click() (a synthetic click doesn't open the system panel either). That call is caught,
  // the files are set on the input and "change" is fired.
  const attachSelectors = '[aria-label="Ekle"], [aria-label="Attach"], [title="Ekle"], [title="Attach"], ' +
    '[data-icon="plus-rounded"], [data-icon="plus"], [data-icon="clip"]';
  function attachButton() {
    const scope = composerBar() || document.querySelector('#main footer');
    if (!scope) return null;
    const all = Array.from(scope.querySelectorAll(attachSelectors));
    const el = all.find(visible) || all[0];
    return el ? (el.closest('button, [role="button"]') || el) : null;
  }
  const mediaItem = '[role="menuitem"][aria-label="Fotoğraflar ve Videolar"], [role="menuitem"][aria-label="Photos & videos" i], ' +
    '[role="menuitem"][aria-label="Photos & Videos" i]';
  const documentItem = '[role="menuitem"][aria-label="Belge"], [role="menuitem"][aria-label="Document" i]';
  function menuItem(media) {
    const el = Array.from(document.querySelectorAll(media ? mediaItem : documentItem)).find(visible);
    return el || null;
  }
  async function pickFiles(files, media) {
    const opener = attachButton();
    if (!opener) return 'no-attach';
    if (!menuItem(media)) {
      press(opener);
      if (!(await waitFor(() => menuItem(media), 2000))) {
        if (attachButton() && attachButton().getAttribute('aria-expanded') === 'true') press(attachButton());
        return 'no-menu-item';
      }
    }
    const before = new Set(document.querySelectorAll('input[type="file"]'));
    let captured = null;
    const proto = HTMLInputElement.prototype;
    const origClick = proto.click, origPicker = proto.showPicker;
    const grab = function () { if (this.type === 'file') { captured = this; return; } return origClick.apply(this, arguments); };
    proto.click = grab;
    if (origPicker) proto.showPicker = function () { if (this.type === 'file') { captured = this; return; } return origPicker.apply(this, arguments); };
    try {
      press(menuItem(media));
      await waitFor(() => captured, 1000);
    } finally {
      proto.click = origClick;
      if (origPicker) proto.showPicker = origPicker;
    }
    const input = captured || Array.from(document.querySelectorAll('input[type="file"]')).find((i) => !before.has(i));
    if (!input) return 'no-input';
    const dt = new DataTransfer();
    for (const f of files) dt.items.add(f);
    try { input.files = dt.files; } catch (e) { return 'no-assign'; }
    if (!input.files || input.files.length !== files.length) return 'no-assign';
    input.dispatchEvent(new Event('input', { bubbles: true }));
    input.dispatchEvent(new Event('change', { bubbles: true }));
    return captured ? 'picked' : 'picked-new';
  }

  function dragEvent(type, dt, x, y) {
    let ev;
    try {
      ev = new DragEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y, dataTransfer: dt });
    } catch (e) {
      ev = new MouseEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y });
    }
    if (ev.dataTransfer !== dt) {
      try { Object.defineProperty(ev, 'dataTransfer', { value: dt }); } catch (e) {}
    }
    return ev;
  }

  async function dropFiles(dt) {
    const main = document.querySelector('#main');
    if (!main) return false;
    const r = main.getBoundingClientRect();
    const x = r.left + r.width / 2, y = r.top + r.height / 2;
    main.dispatchEvent(dragEvent('dragenter', dt, x, y));
    main.dispatchEvent(dragEvent('dragover', dt, x, y));
    // WhatsApp draws its drop layer on the next frame; the drop must land on it.
    await sleep(200);
    const target = document.elementFromPoint(x, y) || main;
    target.dispatchEvent(dragEvent('dragover', dt, x, y));
    target.dispatchEvent(dragEvent('drop', dt, x, y));
    return true;
  }

  function pasteFiles(dt) {
    const box = composerBox();
    if (!box) return false;
    box.focus();
    box.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }));
    return true;
  }

  const matches = (title) => !!(window.__bellcote && window.__bellcote.matches && window.__bellcote.matches(title));
  const isMedia = (f) => /^(image|video)\//.test(f.type || '');

  // asDocument: Attach > Document, so photos and videos go uncompressed.
  async function openPreview(files, asDocument) {
    const tried = [];
    const media = !asDocument && files.every(isMedia);
    const picked = await pickFiles(files, media);
    tried.push('input:' + picked);
    if (picked.startsWith('picked') && await waitFor(previewSend, 5000)) return { ok: true, tried };
    // Drop and paste send photos as compressed media, so skip them when a document is wanted.
    if (asDocument && files.some(isMedia)) return { ok: false, tried };

    const dt = new DataTransfer();
    for (const f of files) dt.items.add(f);
    await dropFiles(dt);
    tried.push('drop');
    if (await waitFor(previewSend, 3000)) return { ok: true, tried };

    tried.push(pasteFiles(dt) ? 'paste' : 'paste:no-composer');
    if (await waitFor(previewSend, 3000)) return { ok: true, tried };
    return { ok: false, tried };
  }

  async function send(title, ids, asDocument) {
    const files = [];
    for (const id of ids || []) {
      const u = uploads.get(id);
      if (u) files.push(new File(u.parts, u.name, { type: u.type || 'application/octet-stream' }));
    }
    discard(ids);
    if (!files.length) return 'no-files';
    // Safety: never drop unless the right chat (exact name) is open.
    if (!matches(title)) return 'wrong-chat';
    // A just-opened chat may not have drawn its composer (and Attach button) yet.
    await waitFor(composerBox, 3000);
    // A preview left over from an earlier attempt (unseen, the page is hidden) blocks every later
    // send, so close it first.
    if (previewSend() && !(await closePreview())) return 'preview-busy';

    const opened = await openPreview(files, !!asDocument);
    if (!opened.ok) return 'no-preview ' + opened.tried.join(',');
    // With large files the Send button stays disabled while the preview is prepared.
    await waitFor(() => {
      const b = previewSend();
      return b && !b.disabled && b.getAttribute('aria-disabled') !== 'true';
    }, 8000);
    if (!matches(title)) { await closePreview(); return 'wrong-chat'; }
    const button = previewSend();
    if (!button) return 'no-preview vanished';
    press(button);
    return (await waitFor(() => !previewSend(), 20000)) ? 'ok' : 'not-sent';
  }

  // Clicks the document; an 'ok…' result means a click was made. No waiting (tests run without a DOM).
  function clickDocument(id, name) {
    const clean = String(id || '').replace(/#\d+$/, '');
    if (!clean) return 'no-message';
    let el = null;
    try { el = document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]'); } catch (e) {}
    if (!el) return 'no-message';
    const row = el.closest('[role="row"]') || el;
    const icon = Array.from(row.querySelectorAll(
      '[data-icon*="download"], [aria-label*="Download"], [aria-label*="download"], [aria-label*="İndir"], [aria-label*="indir"]'
    )).find(outsideQuote);
    if (icon) { fire(icon.closest('button, [role="button"]') || icon); return 'ok'; }
    // An already downloaded document has no button; clicking the document downloads it.
    const doc = Array.from(row.querySelectorAll('[title]')).find((t) => outsideQuote(t) && fileLike.test(t.getAttribute('title') || ''));
    if (doc) { fire(doc.closest('[role="button"]') || doc); return 'ok'; }
    // A document sent from this Mac has neither a download button nor a title with its name; the
    // name is plain text. Click that, else the document icon.
    const clickable = (x) => {
      const c = x.closest('[role="button"], button, a');
      return c && row.contains(c) ? c : x;
    };
    const wanted = String(name || '').trim();
    if (wanted) {
      const byName = Array.from(row.querySelectorAll('span, div')).find((x) =>
        outsideQuote(x) && x.children.length === 0 && (x.textContent || '').trim() === wanted);
      if (byName) { fire(clickable(byName)); return 'ok name'; }
    }
    const docIcon = Array.from(row.querySelectorAll(
      '[data-icon*="PDF"], [data-icon*="document"], [data-icon^="doc"], [data-testid*="document"]'
    )).find(outsideQuote);
    if (docIcon) { fire(clickable(docIcon)); return 'ok icon'; }
    return 'no-button';
  }

  // A document sent from this Mac often ignores the first click: WhatsApp caches the file first and
  // starts the download (an <a download>) only on a later click. Documents it can preview, such as
  // PDFs and images, open WhatsApp's own viewer instead of downloading, and the real Download
  // button is there. So: click, see what happened; if the viewer opened, press Download and close
  // it; if nothing happened, click again a few times. Stop as soon as the download starts, so no
  // second copy is saved.
  async function download(id, name) {
    if (viewerDownload()) await closeViewer(); // may be left open by an earlier attempt
    // The download can start synchronously inside the click, so listen before clicking.
    let started = false;
    const onClick = (e) => {
      const a = e.target && e.target.closest ? e.target.closest('a') : null;
      if (a && (a.hasAttribute('download') || /^blob:/.test(a.href || ''))) started = true;
    };
    document.addEventListener('click', onClick, true);
    try {
      let outcome = clickDocument(id, name);
      if (!outcome.startsWith('ok')) return outcome;
      for (let attempt = 1; ; attempt++) {
        const seen = await waitFor(() => (started ? 'started' : (viewerDownload() ? 'viewer' : null)), 2500);
        if (seen === 'started') return outcome + (attempt > 1 ? ' retry=' + attempt : '');
        if (seen === 'viewer') {
          press(viewerDownload());
          await sleep(300);
          await closeViewer();
          return outcome + ' viewer';
        }
        // A received document's Download button ('ok') may have started the download in the
        // page's own way; clicking again would download a second copy.
        if (!/^ok (name|icon)/.test(outcome)) return outcome;
        if (attempt >= 4) return outcome + ' unconfirmed';
        outcome = clickDocument(id, name);
        if (!outcome.startsWith('ok')) return outcome;
      }
    } finally {
      document.removeEventListener('click', onClick, true);
    }
  }

  // Pressing the bubble opens WhatsApp's media viewer, whose Download button downloads through a
  // blob: link (it arrives in Swift as a WKDownload). The page is invisible, so videos are muted
  // and paused while the viewer is open, and it is closed when done.
  const inChatRow = (el) => !!el.closest('#main [role="row"], #main [data-id]');
  const downloadSelectors =
    '[aria-label="İndir"], [aria-label="Download"], [title="İndir"], [title="Download"], ' +
    '[data-icon="download"], [data-icon*="ic-download"], [data-testid*="download"]';
  function viewerDownload() {
    for (const el of document.querySelectorAll(downloadSelectors)) {
      if (inChatRow(el) || !visible(el)) continue;
      return el.closest('button, [role="button"]') || el;
    }
    const t = Array.from(document.querySelectorAll('svg title'))
      .find((x) => /download/i.test(x.textContent || '') && !inChatRow(x) && visible(x.closest('svg')));
    return t ? (t.closest('button, [role="button"]') || t.closest('svg')) : null;
  }
  // Left on the page by a viewer that would not close: most likely not the media being opened now.
  let leftover = new Set();
  const onScreen = (r) => {
    const x = r.left + r.width / 2, y = r.top + r.height / 2;
    return x >= 0 && y >= 0 && x <= window.innerWidth && y <= window.innerHeight;
  };
  // The lengths written on a video itself, in seconds (not in its caption, and not the message's time).
  function bubbleLengths(scope) {
    const meta = firstOutside(scope, '[data-testid="msg-meta"]');
    const clock = meta ? (meta.textContent || '').trim() : '';
    const video = firstOutside(scope, '[data-testid="video-content"]');
    return !video ? [] : Array.from(video.querySelectorAll('span, div')).filter((el) => el.children.length === 0 && outsideQuote(el) &&
      !el.closest('[data-testid="msg-meta"]')).map((el) => (el.textContent || '').trim())
      .filter((t) => /^(\d+:)?\d{1,2}:\d{2}$/.test(t) && t !== clock)
      .map((t) => t.split(':').reduce((sum, n) => sum * 60 + (+n), 0));
  }
  // Whether the video with this address is as long as the bubble says: true, false, or null when one isn't known.
  function rightLength(src, lengths) {
    const el = Array.from(document.querySelectorAll('video')).find((v) => (v.currentSrc || v.src) === src);
    if (!el || !lengths.length || !isFinite(el.duration) || el.duration <= 0) return null;
    return lengths.some((n) => Math.abs(n - el.duration) <= 1.5);
  }
  function viewerBlob(kind, old) {
    const sel = kind === 'video' ? 'video' : 'img';
    let best = null, bestArea = 0;
    for (const el of document.querySelectorAll(sel)) {
      if (inChatRow(el)) continue;
      const src = el.currentSrc || el.src || '';
      if (!src.startsWith('blob:') || (!old && leftover.has(src))) continue;
      const r = el.getBoundingClientRect();
      // The viewer may keep the videos before and after this one beside the screen.
      if (kind === 'video' && !onScreen(r)) continue;
      if (r.width * r.height > bestArea) { best = src; bestArea = r.width * r.height; }
    }
    return best;
  }
  function hush() {
    try {
      document.querySelectorAll('video, audio').forEach((m) => { m.muted = true; if (!m.paused) m.pause(); });
    } catch (e) {}
  }
  const viewerOpen = () => !!(viewerDownload() || viewerBlob('video') || viewerBlob('img'));
  async function closeViewer() {
    for (let i = 0; i < 3 && viewerOpen(); i++) {
      const x = Array.from(document.querySelectorAll(
        '[aria-label="Kapat"], [aria-label="Close"], [data-icon="x-viewer"], [data-icon="x"], [data-icon*="ic-close"]'))
        .find((el) => !inChatRow(el) && !el.closest('#main footer') && visible(el));
      if (x) press(x.closest('button, [role="button"]') || x);
      else document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true }));
      await waitFor(() => !viewerOpen(), 800);
    }
    hush();
  }

  // An album shows only its first four cells in the chat. For the 5th and later, the viewer opens
  // on the last grid cell (3) and steps with Next.
  function albumRoute(cell) {
    if (cell < 0) return { open: -1, steps: 0 };
    return cell < 4 ? { open: cell, steps: 0 } : { open: 3, steps: cell - 3 };
  }
  const nextSelectors =
    '[aria-label="Sonraki"], [aria-label="Next"], [aria-label="İleri"], [data-icon="chevron-right"], ' +
    '[data-icon="chevron-right-alt"], [data-icon*="ic-chevron-right"]';
  // An album cell can be a video: a playing video means the cell is a video (not its poster).
  const anyBlob = () => viewerBlob('video') || viewerBlob('img');
  // A new cell counts only once an unseen URL appears, so the old cell's low → high resolution swap
  // or the slide animation isn't taken for a step.
  // The URLs of the large images and videos on screen in the viewer (blurred preview included).
  // A change shows that pressing Next worked; the real cell may load later.
  const viewerShown = () => Array.from(document.querySelectorAll('img, video'))
    .filter((el) => !inChatRow(el) && !el.closest('#side, #pane-side') && el.getBoundingClientRect().width > 100)
    .map((el) => el.currentSrc || el.src || '').join('|');
  function pressNext() {
    const button = Array.from(document.querySelectorAll(nextSelectors))
      .find((el) => !inChatRow(el) && !el.closest('#main footer') && visible(el));
    if (button) press(button.closest('button, [role="button"]') || button);
    else document.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', code: 'ArrowRight', keyCode: 39, bubbles: true }));
  }
  async function viewerNext(seen) {
    const before = anyBlob();
    if (before) seen.add(before);
    const start = viewerShown();
    const fresh = () => { const now = anyBlob(); return now && !seen.has(now) ? now : null; };
    // Right after the viewer opens, WhatsApp often ignores the first press (why photos 5 and 6 of a
    // 6-photo album never opened). If nothing on screen changed, press again; if it changed, the
    // step has started and pressing again would skip a cell.
    let moved = null;
    for (let attempt = 0; attempt < 4 && !moved; attempt++) {
      pressNext();
      const seenNow = await waitFor(() => fresh() || (viewerShown() !== start ? 'moving' : null), 1500);
      if (seenNow === 'moving') { moved = await waitFor(fresh, 8000); break; }
      moved = seenNow;
    }
    if (!moved) return false;
    seen.add(moved);
    await sleep(400); // let the transition finish
    return true;
  }

  async function fetchMedia(id, kind, name) {
    // Album cell IDs are "<id>@<index>".
    const cellMatch = String(id || '').match(/@(\d+)$/);
    const cell = cellMatch ? parseInt(cellMatch[1], 10) : -1;
    // Grid lookups always use route.open; cell only sets the number of steps.
    const route = albumRoute(cell);
    const clean = String(id || '').replace(/@\d+$/, '').replace(/#\d+$/, '');
    if (!clean) return 'no-message';
    const row = () => {
      let el = null;
      try { el = document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]'); } catch (e) {}
      return el ? (el.closest('[role="row"]') || el) : null;
    };
    if (!row()) return 'no-message';
    leftover = new Set();
    if (viewerOpen()) {
      await closeViewer();
      leftover = new Set(Array.from(document.querySelectorAll('video'))
        .filter((el) => !inChatRow(el)).map((el) => el.currentSrc || el.src || '').filter(Boolean));
    }

    // Media not downloaded yet has a download button on the bubble: press it first. In an album,
    // only the requested cell's.
    const pending = () => {
      const r = row();
      const s = r && route.open >= 0 ? r.querySelectorAll('[data-testid="media-album-grid-cell"]')[route.open] || r : r;
      return s ? Array.from(s.querySelectorAll('[data-testid="media-state-download"], [data-icon="media-download"]')).find(outsideQuote) : null;
    };
    const p = pending();
    if (p) {
      press(p.closest('button, [role="button"]') || p);
      await waitFor(() => !pending(), 120000);
    }

    const r = row();
    if (!r) return 'no-message';
    const cellBox = route.open >= 0 ? r.querySelectorAll('[data-testid="media-album-grid-cell"]')[route.open] : null;
    if (route.open >= 0 && !cellBox) return 'no-media album-cell';
    const scope = cellBox || r;
    const target = Array.from(scope.querySelectorAll('[data-testid="video-content"], [data-testid="image-thumb"]')).find(outsideQuote) ||
      bigImage(scope);
    if (!target || !target.isConnected) return 'no-media ' + (p ? 'after-download' : 'no-thumb');
    const lengths = kind === 'video' && route.open < 0 ? bubbleLengths(scope) : [];
    press(target.closest('[role="button"]') || target);
    const pressedAt = Date.now();

    const hushTimer = setInterval(hush, 150);
    try {
      // An album cell can be a video; a photo request also accepts a video.
      const grab = route.open >= 0 ? anyBlob
        : () => {
            if (kind !== 'video') return viewerBlob(kind) || (kind === 'photo' ? viewerBlob('video') : null);
            const late = Date.now() - pressedAt > 4000;
            const src = viewerBlob('video');
            // A stuck viewer may hold the very video that was asked for.
            const old = !src && late && viewerBlob('video', true);
            if (old) return rightLength(old, lengths) ? old : null;
            const right = src ? rightLength(src, lengths) : false;
            // The length is known only a moment after the address; don't wait for it for ever.
            return right || (right === null && (!lengths.length || late)) ? src : null;
          };
      const ready = await waitFor(() => viewerDownload() || grab(), 10000);
      if (!ready) {
        const dl = document.querySelectorAll(downloadSelectors).length;
        const vids = document.querySelectorAll('video').length;
        const dialogs = document.querySelectorAll('[role="dialog"]').length;
        await closeViewer();
        return 'no-viewer dl=' + dl + ' video=' + vids + ' dialog=' + dialogs;
      }
      hush();
      // Let the opened cell's media load before stepping, or its late arrival looks like a step.
      if (route.steps > 0) { await waitFor(anyBlob, 8000); await sleep(400); }
      const seen = new Set();
      for (let step = 1; step <= route.steps; step++) {
        if (!(await viewerNext(seen))) { await closeViewer(); return 'no-next step=' + step; }
        hush();
      }
      // A video's blob URL may appear only once it is fully loaded.
      const src = await waitFor(grab, kind === 'video' ? 20000 : 8000);
      let why = 'no-src';
      if (src) {
        try {
          const res = await fetch(src);
          const blob = await res.blob();
          if (blob.size > 0) {
            const token = 'h' + Math.random().toString(36).slice(2, 10);
            held.set(token, blob);
            await closeViewer();
            return { ok: 'blob', token: token, size: blob.size, type: blob.type || '' };
          }
          why = 'empty';
        } catch (e) { why = 'fetch-failed'; } // a MediaSource stream can't be read with fetch
      }
      // Download would save the video on screen: not when that is another one.
      if (kind === 'video' && route.open < 0) {
        const shown = viewerBlob('video');
        const old = Array.from(document.querySelectorAll('video')).some((el) => leftover.has(el.currentSrc || el.src));
        if (shown ? rightLength(shown, lengths) === false : old) { await closeViewer(); return 'other-video ' + why; }
      }
      const button = viewerDownload();
      if (!button) { await closeViewer(); return 'no-download ' + why; }
      const label = button.getAttribute('aria-label') || button.getAttribute('data-icon') ||
        button.getAttribute('data-testid') || button.tagName;
      await waitFor(() => !button.disabled && button.getAttribute('aria-disabled') !== 'true', 3000);
      press(button);
      await sleep(600);
      await closeViewer();
      return 'ok button=' + label + ' blob=' + why;
    } finally {
      clearInterval(hushTimer);
      hush();
    }
  }

  // Voice messages: WhatsApp plays one through an <audio> that is never on the page. Pressing its Play button is
  // the only way to that element, so play() is caught for that moment: the page stays silent and the file is
  // read from the element's blob: URL. WhatsApp tells the sender "played" when the element reports "playing",
  // which it doesn't here; voicePlayed() passes that on once Bellcote really plays the message.
  let voiceTail = Promise.resolve();
  let voiceRound = 0; // goes up when the app no longer wants the message being fetched
  function voiceAudio(id) {
    const run = voiceTail.then(() => catchVoice(id));
    voiceTail = run.then(() => {}, () => {});
    return run;
  }
  async function catchVoice(id) {
    const clean = String(id || '').replace(/#\d+$/, '');
    const row = () => {
      let el = null;
      try { el = clean ? document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]') : null; } catch (e) {}
      return el ? (el.closest('[role="row"]') || el) : null;
    };
    if (!row()) return 'no-message';
    const round = voiceRound;
    // Also when the chat was closed: its audio never gets an address any more.
    const over = () => voiceRound !== round || !row();
    const find = (sel) => { const r = row(); return r ? firstOutside(r, sel) : null; };
    // Not downloaded yet: a download button takes the place of Play.
    const pending = () => find('[data-testid="media-state-download"], [data-icon="media-download"]');
    const p = pending();
    if (p) {
      press(p.closest('button, [role="button"]') || p);
      await waitFor(() => over() || !pending(), 60000);
      if (over()) return 'abandoned';
    }
    const button = find('[data-testid="ptt_audio_body"] button, [data-testid*="audio_body"] button');
    if (!button) return 'no-play-button';
    let audio = null;
    const proto = HTMLMediaElement.prototype, real = proto.play;
    const src = (el) => el.currentSrc || el.src || '';
    const hook = function () {
      // WhatsApp's own sounds (a message arriving just now) have a normal URL and play as usual.
      if (audio || this.tagName !== 'AUDIO' || (src(this) && !/^blob:/.test(src(this)))) return real.apply(this, arguments);
      audio = this;
      return Promise.resolve();
    };
    proto.play = hook;
    try {
      press(button);
      await waitFor(() => audio, 1500); // the click calls play() at once
    } finally {
      if (proto.play === hook) proto.play = real;
    }
    if (!audio) return 'no-audio';
    // The address arrives once the file is downloaded.
    await waitFor(() => over() || /^blob:/.test(src(audio)), 60000);
    return /^blob:/.test(src(audio)) ? { audio: audio, src: src(audio) } : (over() ? 'abandoned' : 'no-src');
  }
  async function fetchVoice(id) {
    const voice = await voiceAudio(id);
    if (typeof voice === 'string') return voice;
    try {
      const blob = await (await fetch(voice.src)).blob();
      if (!blob.size) return 'empty';
      const token = 'h' + Math.random().toString(36).slice(2, 10);
      held.set(token, blob);
      return { ok: 'blob', token: token, size: blob.size, type: blob.type || '' };
    } catch (e) { return 'fetch-failed'; }
  }
  // Live (2026-12): when a row leaves the viewport, WhatsApp empties it and withdraws its audio's blob: URL. If
  // that happens in between, show the row again and try once more.
  async function voiceShown(id, fn) {
    let result = await withRowShown(id, () => fn(id));
    if (typeof result === 'string' && /^(fetch-failed|no-play-button|no-audio|no-src)$/.test(result)) {
      await sleep(400);
      result = await withRowShown(id, () => fn(id));
    }
    return result;
  }
  async function voicePlayed(id) {
    const voice = await voiceAudio(id);
    if (typeof voice === 'string') return voice;
    voice.audio.dispatchEvent(new Event('playing'));
    return 'ok';
  }

  // Recording a voice message with WhatsApp's own recorder, which takes the compose box's place. Live (2026-12):
  // its buttons carry no data-testid, although WhatsApp Web's script names one, but the icon's name is in
  // <svg><title> in any language. From the script: it throws away anything under a second, and keeps a paused
  // recording in its chat when another one opens. Whether it is listening is read from the microphone's own
  // track, which it stops on every pause.
  const voiceParts = {
    start: ['ptt-ready-btn', /^(?:wds-)?ic-mic(?:-filled)?$/],
    cancel: ['ptt-cancel-btn', /^(?:wds-)?ic-delete(?:-filled)?$/],
    toggle: ['ptt-pause-and-resume-recording-button', /^(?:wds-)?ic-(?:pause|keyboard-voice)(?:-filled)?$/],
    send: ['ptt-send-btn', /^(?:wds-)?ic-send(?:-filled)?$/],
  };
  function voicePart(name) {
    const [id, icon] = voiceParts[name];
    const named = Array.from(document.querySelectorAll('#main footer [data-testid="' + id + '"]')).find(visible);
    if (named) return named;
    for (const title of document.querySelectorAll('#main footer svg title')) {
      const button = icon.test((title.textContent || '').trim()) && title.closest('button, [role="button"]');
      if (button && visible(button)) return button;
    }
    return null;
  }
  // For the log when something isn't found.
  const footerIcons = () =>
    Array.from(document.querySelectorAll('#main footer svg title')).map((t) => t.textContent).join(',');
  const recorderOpen = () => !!voicePart('cancel');
  const mics = new Set(); // every stream handed out and not stopped by us yet
  let micWanted = false;  // a stream that arrives while this is false is stopped at once
  let micCalls = 0, micPending = 0;
  const live = (stream) => stream.getTracks().some((t) => t.readyState === 'live');
  const listening = () => Array.from(mics).some(live);
  const silence = (stream) => stream.getTracks().forEach((t) => t.stop());
  // How loud the microphone is, for the waveform in Bellcote's bar. It only listens in on the stream WhatsApp
  // records, plays nothing, and closes with it; without it the recording works the same.
  let meter = null;
  function closeContext(context) {
    try { Promise.resolve(context.close()).catch(() => {}); } catch (e) {}
  }
  function closeMeter() {
    if (!meter) return;
    const old = meter;
    meter = null;
    try { old.source.disconnect(); } catch (e) {}
    closeContext(old.context);
  }
  function openMeter(stream) {
    closeMeter();
    let context = null;
    try {
      context = new (window.AudioContext || window.webkitAudioContext)();
      const source = context.createMediaStreamSource(stream);
      const analyser = context.createAnalyser();
      analyser.fftSize = 8192; // about the 200 ms between two looks
      source.connect(analyser);
      if (context.state === 'suspended') context.resume().catch(() => {});
      meter = { context: context, source: source, analyser: analyser, samples: new Float32Array(analyser.fftSize) };
    } catch (e) { if (context) closeContext(context); }
  }
  // The loudness of the older and the newer half of the last look.
  function loudness() {
    if (!meter || meter.context.state !== 'running') return null; // suspended: only silence to read
    const s = meter.samples, half = s.length / 2;
    try { meter.analyser.getFloatTimeDomainData(s); } catch (e) { return null; }
    return [0, half].map((from) => {
      let sum = 0;
      for (let i = from; i < from + half; i++) sum += s[i] * s[i];
      return Math.sqrt(sum / half);
    });
  }
  function releaseMic() {
    micWanted = false;
    closeMeter();
    mics.forEach(silence);
    mics.clear();
  }
  let recordRound = 0; // goes up on every start and cancel
  let recordStart = Promise.resolve();
  let recordSwitch = Promise.resolve(); // pausing and going on, one after the other
  let recordTimer = null;
  function catchMic() {
    const devices = navigator.mediaDevices;
    if (!devices || !devices.getUserMedia) return false;
    if (devices.__wbCaught) return true;
    const real = devices.getUserMedia;
    devices.getUserMedia = function () {
      micCalls++;
      micPending++;
      return real.apply(devices, arguments).then((stream) => {
        micPending--;
        // Too late: hand it over silent, so WhatsApp opens its recorder as usual and it can be closed.
        if (micWanted) { mics.add(stream); openMeter(stream); } else silence(stream);
        return stream;
      }, (e) => { micPending--; throw e; });
    };
    devices.__wbCaught = true;
    return true;
  }
  function recordedSeconds() {
    const timer = Array.from(document.querySelectorAll('#main [role="timer"]')).find(visible);
    const parts = String((timer && timer.textContent) || '').trim().split(':').map((p) => parseInt(p, 10));
    return parts.length > 1 && parts.every((p) => p >= 0) ? parts.reduce((sum, p) => sum * 60 + p, 0) : null;
  }
  function watchRecorder(on) {
    if (recordTimer) { clearInterval(recordTimer); recordTimer = null; }
    if (!on) return;
    let last = '', seconds = 0, missing = 0;
    recordTimer = setInterval(() => {
      // One look can fall into a redraw.
      missing = recorderOpen() ? 0 : missing + 1;
      if (missing === 1) return;
      const state = missing ? 'gone' : (listening() ? 'recording' : 'paused');
      const now = recordedSeconds();
      if (now !== null) seconds = now;
      if (state + seconds !== last) {
        last = state + seconds;
        post({ type: 'voiceRecording', state: state, seconds: seconds });
      }
      const levels = state === 'recording' && loudness();
      if (levels) post({ type: 'voiceLevels', levels: levels });
      if (missing) { watchRecorder(false); releaseMic(); }
    }, 200);
  }
  // `opening`: a start was pressed, so the recorder may still be about to appear.
  async function closeRecorder(opening) {
    watchRecorder(false);
    releaseMic(); // first: whatever the page does, nothing may go on listening
    if (micPending) { opening = true; await waitFor(() => !micPending, 10000); }
    if (opening) await waitFor(recorderOpen, 1500);
    const x = voicePart('cancel');
    if (x) press(x);
    return !!(await waitFor(() => !recorderOpen(), 1500));
  }
  function voiceStart(title) {
    const round = ++recordRound;
    const run = recordStart.then(() => startRecorder(title, round));
    recordStart = run.then(() => {}, () => {});
    return run;
  }
  async function startRecorder(title, round) {
    const over = () => recordRound !== round;
    if (over()) return 'cancelled';
    if (!matches(title)) return 'wrong-chat';
    if (!catchMic()) return 'no-microphone';
    if (recorderOpen() && !(await closeRecorder(false))) return 'recorder-busy';
    const button = await waitFor(() => over() || voicePart('start'), 3000);
    if (over()) return 'cancelled';
    if (!button) return 'no-mic-button icons=' + footerIcons();
    // WhatsApp starts on mousedown and again on click. A second start would open a second microphone, so click
    // only if the first did nothing.
    micWanted = true;
    const calls = micCalls;
    const down = (type) => button.dispatchEvent(
      new MouseEvent(type, { bubbles: true, cancelable: true, view: window, button: 0 }));
    down('mousedown');
    down('mouseup');
    if (!(await waitFor(() => over() || recorderOpen() || micCalls > calls, 3000))) down('click');
    const ready = await waitFor(() => over() || (recorderOpen() && listening()), 8000);
    if (over() || !matches(title)) { await closeRecorder(true); return over() ? 'cancelled' : 'wrong-chat'; }
    if (!ready) {
      const why = 'not-started recorder=' + recorderOpen() + ' mic=' + listening() + ' asked=' + (micCalls - calls) +
        ' icons=' + footerIcons();
      await closeRecorder(true);
      return why;
    }
    watchRecorder(true);
    return 'ok';
  }
  // A pause waits for a resume under way, or it would find nothing to pause and the microphone would open after it.
  function voiceToggle(on) {
    const round = recordRound;
    const run = recordSwitch.then(() => switchRecorder(on, round));
    recordSwitch = run.then(() => {}, () => {});
    return run;
  }
  async function switchRecorder(on, round) {
    const over = () => recordRound !== round;
    if (over() || !recorderOpen()) return 'gone';
    if (listening() === on) return 'ok';
    const button = voicePart('toggle');
    if (!button) { if (!on) releaseMic(); return 'no-button'; }
    if (on) micWanted = true;
    press(button);
    await waitFor(() => over() || listening() === on, 5000);
    if (over()) return 'gone';
    const done = listening() === on;
    if (!on || !done) releaseMic();
    return done ? 'ok' : 'not-switched';
  }
  async function voiceCancel() {
    recordRound++;
    releaseMic();
    await recordStart; // a start under way notices and closes its recorder itself
    await recordSwitch;
    return (await closeRecorder(false)) ? 'ok' : 'not-closed';
  }
  async function voiceSend(title, replyTo) {
    await recordSwitch;
    const outcome = await sendRecorded(title, replyTo);
    // Not sent: the recording stays, but paused. Nobody may be looking any more.
    if (outcome !== 'ok' && recorderOpen()) await voiceToggle(false);
    return outcome;
  }
  async function sendRecorded(title, replyTo) {
    if (!recorderOpen()) return 'gone';
    if (!matches(title)) return 'wrong-chat';
    // Setting the quote takes a moment, which must not end up in the message.
    if (replyTo && (await voiceToggle(false)) !== 'ok') return 'not-paused';
    // The quote belongs to the chat, not to the compose box, so it can be set while the recorder is open.
    const quoted = replyTo ? await withRowShown(replyTo, () => reply(title, replyTo)) : await clearReply();
    if (quoted !== 'ok') { if (replyTo) await clearReply(); return 'reply: ' + quoted; }
    if (!recorderOpen()) return 'gone';
    if (!matches(title)) return 'wrong-chat';
    const button = voicePart('send');
    if (!button) return 'no-send-button';
    watchRecorder(false);
    press(button);
    if (await waitFor(() => !recorderOpen(), 10000)) { releaseMic(); return 'ok'; }
    watchRecorder(true);
    return 'not-sent';
  }

  const held = new Map();
  function readHeld(token, offset, length) {
    const blob = held.get(token);
    if (!blob) return Promise.resolve(null);
    const part = blob.slice(offset, offset + length);
    // FileReader encodes on the browser's own thread, so the page doesn't stall.
    return new Promise((resolve) => {
      const r = new FileReader();
      r.onload = () => {
        const s = String(r.result || '');
        const comma = s.indexOf(',');
        resolve(comma >= 0 ? s.slice(comma + 1) : '');
      };
      r.onerror = () => resolve(null);
      r.readAsDataURL(part);
    });
  }
  function releaseHeld(token) { held.delete(token); return true; }

  // WhatsApp empties rows outside the viewport (data-id stays, the bubble goes). For downloads and
  // the viewer the row is scrolled into view and filled first, then the box is scrolled back to
  // the bottom so new messages keep rendering.
  const scrollLock = window.__wbScrollLock || (window.__wbScrollLock = { tail: Promise.resolve(), busy: 0 });
  function locked(fn) {
    const run = scrollLock.tail.then(fn, fn);
    scrollLock.busy = (scrollLock.busy || 0) + 1;
    scrollLock.tail = run.then(() => {}, () => {}).then(() => { scrollLock.busy--; });
    return run;
  }

  // A filled (or unknown) row runs fn right away, in the same call; only a scroll returns a Promise. That path
  // doesn't take the lock, so it is counted: the bridge's catchUp must not scroll the row away meanwhile.
  function rowInUse(fn) {
    scrollLock.rows = (scrollLock.rows || 0) + 1;
    const done = () => { scrollLock.rows--; };
    let result;
    try { result = fn(); } catch (e) { done(); throw e; }
    if (result && typeof result.then === 'function') result.then(done, done); else done();
    return result;
  }
  function withRowShown(id, fn) {
    const clean = String(id || '').replace(/@\d+$/, '').replace(/#\d+$/, '');
    let el = null;
    try { el = clean ? document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]') : null; } catch (e) {}
    const row = el && (el.closest('[role="row"]') || el);
    // If it can't be checked, treat it as filled so the direct path runs as before.
    const filled = () => {
      try { return !!row.querySelector('[data-testid="msg-container"], [data-testid="image-album"], [data-testid="media-album"], .message-in, .message-out'); } catch (e) { return true; }
    };
    if (!row) {
      const back = clean && window.__bellcote && window.__bellcote.withRowBack && window.__bellcote.withRowBack(clean, fn);
      return back || rowInUse(fn);
    }
    if (filled()) return rowInUse(fn);
    let scroller = row.parentElement;
    while (scroller && scroller !== document.body) {
      const cs = getComputedStyle(scroller);
      if ((cs.overflowY === 'auto' || cs.overflowY === 'scroll') && scroller.scrollHeight > scroller.clientHeight) break;
      scroller = scroller.parentElement;
    }
    return locked(async () => {
      row.scrollIntoView({ block: 'center' });
      await waitFor(filled, 2000);
      try { return await fn(); } finally {
        if (scroller && scroller !== document.body) scroller.scrollTop = scroller.scrollHeight;
      }
    });
  }

  // loadOlder moves the row of a photo or video away while it is being opened: let it finish first, and try
  // once more when it started in between.
  async function mediaShown(id, fn) {
    if (scrollLock.busy > 0) await locked(() => {});
    const result = await withRowShown(id, fn);
    if (result !== 'no-message' && result !== 'no-media after-download') return result;
    await locked(() => {});
    return withRowShown(id, fn);
  }

  // Reply: right-click the message → Reply. The quote appears above the composer, and the normal
  // text send (insert + submit) then sends it as a reply.
  const footerQuote = () => document.querySelector('#main footer [data-testid="quoted-message"]');
  function replyItem() {
    return Array.from(document.querySelectorAll('[role="menuitem"]')).find((e) =>
      visible(e) && (e.querySelector('[data-icon="ic-reply"], [data-icon="reply"]') ||
        /^(cevapla|yanıtla|yanitla|reply)$/i.test((e.getAttribute('aria-label') || '').trim()))) || null;
  }
  function escapeMenu() {
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true }));
  }
  function quoteCancel() {
    const q = footerQuote();
    let scope = q && q.parentElement;
    for (let i = 0; scope && i < 6; i++, scope = scope.parentElement) {
      const x = Array.from(scope.querySelectorAll(
        'button[aria-label="İptal"], button[aria-label="Cancel" i], [role="button"][aria-label="İptal"], [role="button"][aria-label="Cancel" i]'
      )).find(visible);
      if (x) return x;
    }
    // Other languages: the single "x" icon button next to the quote.
    scope = q && q.parentElement;
    for (let i = 0; scope && i < 4; i++, scope = scope.parentElement) {
      const icon = Array.from(scope.querySelectorAll('[data-icon="x"], [data-icon*="close"], [data-icon="ic-close"]')).find(visible);
      const b = icon && icon.closest('button, [role="button"]');
      if (b) return b;
    }
    return null;
  }
  async function clearReply() {
    if (!footerQuote()) return 'ok';
    const x = quoteCancel();
    if (!x) return 'no-cancel';
    press(x);
    return (await waitFor(() => !footerQuote(), 1500)) ? 'ok' : 'not-cleared';
  }
  async function reply(title, id) {
    if (window.__bellcote && !window.__bellcote.matches(title)) return 'wrong-chat';
    // Close a stale quote first so the new one can be verified.
    if (footerQuote() && (await clearReply()) !== 'ok') return 'stale-quote';
    const clean = String(id || '').replace(/#\d+$/, '');
    let el = null;
    try { el = clean ? document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]') : null; } catch (e) {}
    if (!el) return 'no-message';
    const row = el.closest('[role="row"]') || el;
    const box = row.querySelector('[data-testid="msg-container"]') || row.querySelector('.message-in, .message-out');
    if (!box) return 'no-bubble';
    const target = Array.from(box.querySelectorAll('[data-testid="selectable-text"], span.selectable-text')).find(outsideQuote) || box;
    const r = box.getBoundingClientRect();
    target.dispatchEvent(new MouseEvent('contextmenu', {
      bubbles: true, cancelable: true, view: window, button: 2, buttons: 2,
      clientX: r.x + r.width / 2, clientY: r.y + r.height / 2
    }));
    const item = await waitFor(replyItem, 1500);
    if (!item) { escapeMenu(); return 'no-reply-item'; }
    press(item);
    return (await waitFor(footerQuote, 1500)) ? 'ok' : 'no-quote';
  }

  // Reacts through WhatsApp's own React button, which it draws only while the pointer is over the message. It opens
  // a role=dialog with six emoji buttons, where aria-pressed marks your own reaction (live, 2026-12). Choosing
  // the emoji you already reacted with takes the reaction back, as in WhatsApp.
  // The skin tone chosen in WhatsApp and the variation selector don't matter for finding the button.
  const plainEmoji = (s) => String(s || '').replace(/\uFE0F|\uD83C[\uDFFB-\uDFFF]/g, '');
  const trayButtons = () => Array.from(document.querySelectorAll('[role="dialog"] button[aria-pressed]'))
    .filter((b) => b.querySelector('img[alt]') && visible(b));
  // The page doesn't say which message a tray belongs to. So a call uses only a tray that opened after its own
  // click, and after a tray that never came no other reaction starts until a late one can't be taken for its own.
  const TRAY_WAIT_MS = 4000, TRAY_LATE_MS = 10000;
  let trayLateUntil = 0;
  async function react(title, id, emoji) {
    if (window.__bellcote && !window.__bellcote.matches(title)) return 'wrong-chat';
    if (Date.now() < trayLateUntil) return 'busy';
    if (trayButtons().length) {
      escapeMenu();
      if (!(await waitFor(() => !trayButtons().length, 1500))) return 'busy';
    }
    const clean = String(id || '').replace(/#\d+$/, '');
    let el = null;
    try { el = clean ? document.querySelector('#main [data-id="' + CSS.escape(clean) + '"]') : null; } catch (e) {}
    if (!el) return 'no-message';
    const row = el.closest('[role="row"]') || el;
    const inner = el.firstElementChild;
    const targets = [el, inner, inner && inner.firstElementChild, row.querySelector('[data-testid="msg-container"]')].filter(Boolean);
    const point = (types) => { for (const t of types) for (const x of targets) x.dispatchEvent(new MouseEvent(t, { bubbles: true, view: window })); };
    const shown = () => {
      const b = row.querySelector('[data-testid="reaction-bubble"]');
      return b ? Array.from(b.querySelectorAll('img[alt]')).map((x) => x.getAttribute('alt')).join() + '|' + b.textContent : '';
    };
    point(['mouseover', 'mouseenter', 'mousemove']);
    try {
      const open = await waitFor(() => row.querySelector('[data-testid="reaction-entry-point"]'), 1500);
      if (!open) return 'no-react-button';
      press(open);
      const buttons = await waitFor(() => { const b = trayButtons(); return b.length ? b : null; }, TRAY_WAIT_MS);
      if (!buttons) {
        trayLateUntil = Date.now() + TRAY_LATE_MS;
        waitFor(() => trayButtons().length > 0, TRAY_LATE_MS).then((late) => { if (late) escapeMenu(); });
        return 'no-tray';
      }
      const button = buttons.find((b) => plainEmoji(b.querySelector('img[alt]').getAttribute('alt')) === plainEmoji(emoji));
      if (!button) { escapeMenu(); return 'no-emoji'; }
      if (!el.isConnected || (window.__bellcote && !window.__bellcote.matches(title))) { escapeMenu(); return 'wrong-chat'; }
      const before = shown();
      press(button);
      // The message says whether it worked; the tray may go a moment before or after it changes.
      const changed = () => shown() !== before;
      await waitFor(() => changed() || !trayButtons().length, 5000);
      const done = await waitFor(changed, 1500);
      // Published now: `withRowShown` scrolls away next, and WhatsApp may empty the row before the timer reads it.
      if (done && window.__bellcote) window.__bellcote.refreshMessages();
      // Esc only for a tray that stays: with nothing else open, WhatsApp may close the chat on it.
      const closed = await waitFor(() => !trayButtons().length, 1500);
      if (!closed) escapeMenu();
      if (done) return 'ok';
      // Also when a group's emoji and number stay the same after a swap, so this isn't an error.
      return closed ? 'unchanged' : 'not-confirmed';
    } finally { point(['mouseout', 'mouseleave']); }
  }

  window.__wbMedia = { describe, begin, append, discard, send, closePreview, closeViewer, readHeld, releaseHeld, albumRoute,
                       download: (id, name) => withRowShown(id, () => download(id, name)),
                       clickDocument,
                       reply: (title, id) => withRowShown(id, () => reply(title, id)),
                       react: (title, id, emoji) => withRowShown(id, () => react(title, id, emoji)),
                       clearReply: () => clearReply(),
                       abandonVoice: () => { voiceRound++; return true; },
                       voicePlayed: (id) => voiceShown(id, voicePlayed),
                       voiceStart, voiceCancel, voiceSend,
                       voicePause: () => voiceToggle(false),
                       voiceResume: () => voiceToggle(true),
                       fetchMedia: (id, kind, name) => kind === 'audio' ? voiceShown(id, fetchVoice)
                         : mediaShown(id, () => fetchMedia(id, kind, name)) };
})();
"""#
}
