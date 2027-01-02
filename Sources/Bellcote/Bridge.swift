/// Script injected into WhatsApp Web. It replaces the Notification API so notifications reach
/// Swift (no system alert), reports the chat list and the open chat's messages, and runs the
/// compact layout.
enum Bridge {
    /// Reads WhatsApp's "typing…" / "recording audio…" line (EN / TR), with the sender's name before it in
    /// groups. The whole line must match and end in an ellipsis. Live (2026-12): Turkish WhatsApp shows
    /// "ses kaydediliyor..." in the chat row while someone records, and nothing in the header. On its own so tests can run it without a page.
    static let typingParser = #"""
  function parseTyping(s) {
    const t = String(s || '').replace(/[\s\u00a0\u200e\u200f\u202a-\u202e\u2066-\u2069]+/g, ' ').trim();
    if (t.length > 120) return null;
    const m = t.match(/^(?:(.+?):? (?:(?:is|are) )?)?(typing|yazıyor|recording audio|ses kayded(?:iyor|iliyor))(?:…|\.\.\.)$/i);
    if (!m) return null;
    const kind = /^(?:typing|yazıyor)$/i.test(m[2]) ? 'typing' : 'recording';
    return { kind: kind, who: (m[1] || '').trim() };
  }
"""#

    /// Takes WebRTC away from the page. On a ringing call WhatsApp would look for network paths, and macOS
    /// would ask whether Bellcote may find devices on local networks. Without it WhatsApp treats the browser
    /// as one that can't call (read from its code, 2026-12): calls don't start here, missed calls still show
    /// in the chat. Nothing else in WhatsApp Web uses it; voice messages record with `getUserMedia`.
    static let noCalls = "delete window.RTCPeerConnection;"

    static let script = #"""
(function () {
  if (window.__bellcote) return;
  \#(noCalls)

  const SEL = \#(Selectors.json);
  const qk = (key, root) => {
    for (const s of SEL[key] || []) {
      try { const el = (root || document).querySelector(s); if (el) return el; } catch (e) {}
    }
    return null;
  };
  const qak = (key, root) => {
    for (const s of SEL[key] || []) {
      try { const l = (root || document).querySelectorAll(s); if (l.length) return Array.from(l); } catch (e) {}
    }
    return [];
  };
  const within = (el, key) => !!el && (SEL[key] || []).some((s) => {
    try { return !!el.closest(s); } catch (e) { return false; }
  });

  let seq = 0;
  const post = (m) => {
    try { window.webkit.messageHandlers.bellcote.postMessage(m); } catch (e) {}
  };

  class WBNotification extends EventTarget {
    constructor(title, options) {
      super();
      options = options || {};
      this.title = String(title || '');
      this.body = String(options.body || '');
      this.tag = options.tag || '';
      this.data = options.data;
      this.icon = options.icon;
      this.onclick = null; this.onshow = null; this.onclose = null; this.onerror = null;

      const id = 'n' + (++seq) + '_' + Date.now();

      post({ type: 'notify', id: id, title: this.title, body: this.body,
             tag: typeof this.tag === 'string' ? this.tag : '' });
      setTimeout(() => {
        const ev = new Event('show');
        this.dispatchEvent(ev);
        if (typeof this.onshow === 'function') this.onshow(ev);
      }, 0);
    }
    close() {}
    static get permission() { return 'granted'; }
    static requestPermission(cb) {
      if (typeof cb === 'function') cb('granted');
      return Promise.resolve('granted');
    }
  }
  Object.defineProperty(window, 'Notification', {
    value: WBNotification, writable: true, configurable: true
  });

  // Some versions ask for permission through navigator.permissions.
  try {
    const q = navigator.permissions && navigator.permissions.query.bind(navigator.permissions);
    if (q) {
      navigator.permissions.query = (d) =>
        d && d.name === 'notifications'
          ? Promise.resolve({ state: 'granted', onchange: null })
          : q(d);
    }
  } catch (e) {}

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

  const composer = () => qk('composer');

  // Exact match on the header name or the selected row: "Ali" must not match "Ali Veli" or a
  // group whose member list mentions Ali.
  const norm = (s) => String(s || '').replace(/[\s\u00a0\u200e\u200f]+/g, ' ').trim().toLowerCase();
  function headerNames() {
    const header = qk('conversationHeader');
    if (!header) return [];
    const names = Array.from(header.querySelectorAll('[title]')).map((e) => e.getAttribute('title'));
    const first = qk('headerName', header);
    if (first) names.push(textOf(first));
    return names.map(norm).filter(Boolean);
  }
  function matchInfo(title) {
    const t = norm(title);
    const names = headerNames();
    const byHeader = !!t && names.includes(t);
    const sel = chatRows().find(rowSelected);
    const bySelection = !!sel && norm(rowTitle(sel)) === t;
    return { ok: byHeader || bySelection, header: names.length ? (byHeader ? 'match' : 'differs') : 'none',
             selection: sel ? (bySelection ? 'match' : 'differs') : 'none' };
  }
  const chatMatches = (title) => matchInfo(title).ok;

  function chatRows() {
    const pane = qk('chatPane');
    if (!pane) return [];
    const rows = qak('chatRow', pane);
    // The list is virtualized: DOM order isn't visual order, so sort by position.
    return rows
      .map((r) => ({ r: r, top: r.getBoundingClientRect().top }))
      .sort((a, b) => a.top - b.top)
      .map((x) => x.r);
  }

  const titleSpan = (row) => qk('rowTitle', row);
  const rowTitle = (row) => {
    const t = titleSpan(row);
    return t ? (t.getAttribute('title') || '').trim() : '';
  };
  // Stable chat ID (e.g. 905xx@c.us, …@g.us, …@lid) from WhatsApp Web's React row key
  // "chat-<id>". Internal and may change; '' makes Swift fall back to the title.
  let fiberProp = null;
  function rowKey(row) {
    try {
      if (!fiberProp || !(fiberProp in row)) fiberProp = Object.keys(row).find((k) => k.startsWith('__reactFiber')) || null;
      let f = fiberProp ? row[fiberProp] : null;
      for (let i = 0; i < 10 && f; i++, f = f.return) {
        if (typeof f.key === 'string' && f.key.startsWith('chat-')) return f.key.slice(5);
      }
    } catch (e) {}
    return '';
  }
  const rowPinned = (row) => !!qk('rowPinned', row);
  const rowSelected = (row) =>
    row.getAttribute('aria-selected') === 'true' || !!qk('rowSelected', row);
  function rowUnread(row) {
    const el = qk('rowUnread', row);
    if (!el) return 0;
    const m = (el.getAttribute('aria-label') || el.textContent || '').match(/\d+/);
    return m ? parseInt(m[0], 10) : 1;
  }

  function currentKey(rows) {
    // Only the selected row is reliable: the header name may belong to another chat with the same name.
    for (const r of rows) if (rowSelected(r)) return rowKey(r);
    return '';
  }

  function currentTitle(rows) {
    for (const r of rows) if (rowSelected(r)) return rowTitle(r);
    const header = qk('conversationHeader');
    const h = header && qk('headerName', header);
    return h ? (h.getAttribute('title') || h.innerText || '').trim() : '';
  }

  // Avatars become data: URLs here, so Swift never fetches a URL itself (no external network calls).
  const avatarCache = new Map();
  async function avatarURL(src) {
    if (!src) return '';
    if (src.startsWith('data:')) return src;
    if (avatarCache.has(src)) return avatarCache.get(src);
    const failedAt = avatarFailed.get(src);
    if (failedAt && Date.now() - failedAt < AVATAR_RETRY_MS) return '';
    // A fetch has no timeout of its own: a half-dead connection (after sleep or a network change) leaves it
    // waiting forever, and publish() with it, so the chat list never arrived until a reload.
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), AVATAR_TIMEOUT_MS);
    try {
      const blob = await (await fetch(src, { signal: abort.signal })).blob();
      const data = await new Promise((res) => {
        const fr = new FileReader();
        fr.onload = () => res(String(fr.result || ''));
        fr.onerror = () => res('');
        fr.readAsDataURL(blob);
      });
      avatarCache.set(src, data);
      if (avatarCache.size > 200) avatarCache.delete(avatarCache.keys().next().value);
      avatarFailed.delete(src);
      return data;
    } catch (e) {
      // Not retried every pass, but again after a while: a timeout may have been a passing network problem.
      avatarFailed.set(src, Date.now());
      if (avatarFailed.size > 200) avatarFailed.delete(avatarFailed.keys().next().value);
      return '';
    } finally { clearTimeout(timer); }
  }
  const avatarFailed = new Map();
  const AVATAR_TIMEOUT_MS = 5000;
  const AVATAR_RETRY_MS = 60000;

  // Compact layout moves the chat list off-screen instead of hiding it, so the virtualized list
  // keeps rendering rows.
  let compact = true;
  let styled = [];
  function setStyle(el, props) {
    if (!styled.some((s) => s[0] === el)) styled.push([el, el.style.cssText]);
    Object.assign(el.style, props);
  }
  function clearLayout() {
    styled.forEach(([el, css]) => { el.style.cssText = css; });
    styled = [];
  }
  function lca(a, b) {
    const seen = new Set();
    for (let x = a; x; x = x.parentElement) seen.add(x);
    for (let y = b; y; y = y.parentElement) if (seen.has(y)) return y;
    return null;
  }
  function childOf(anc, el) {
    let x = el;
    while (x && x.parentElement !== anc) x = x.parentElement;
    return x;
  }
  // Reset WhatsApp's min-widths so messages don't overflow the narrow popover.
  const fitCSS = `
    html.wb-compact, html.wb-compact body, html.wb-compact #app { min-width: 0 !important; }
    html.wb-compact #main { min-width: 0 !important; max-width: 100% !important; overflow-x: hidden !important; }
    html.wb-compact #main [role="application"], html.wb-compact #main [role="row"],
    html.wb-compact #main [data-id], html.wb-compact #main .message-in, html.wb-compact #main .message-out,
    html.wb-compact #main [data-pre-plain-text] { min-width: 0 !important; max-width: 100% !important; }
    html.wb-compact #main .copyable-text, html.wb-compact #main .selectable-text,
    html.wb-compact #main [data-pre-plain-text] * {
      overflow-wrap: anywhere !important; word-break: break-word !important;
    }
    html.wb-compact #main img, html.wb-compact #main video { max-width: 100% !important; height: auto; }
  `;
  function ensureFitStyle() {
    if (document.getElementById('wb-fit')) return;
    const st = document.createElement('style');
    st.id = 'wb-fit';
    st.textContent = fitCSS;
    (document.head || document.documentElement).appendChild(st);
  }
  function fitAncestors(main) {
    for (let x = main; x && x !== document.documentElement; x = x.parentElement) {
      if (parseFloat(getComputedStyle(x).minWidth) > 0) setStyle(x, { minWidth: '0' });
    }
  }

  function applyLayout() {
    const side = qk('sidePanel'), main = qk('mainPanel');
    document.documentElement.classList.toggle('wb-compact', compact);
    if (compact) ensureFitStyle();
    if (!compact || !side || !main) { if (styled.length) clearLayout(); return; }
    const root = lca(side, main);
    if (!root) return;
    const sp = childOf(root, side), mp = childOf(root, main);
    if (!sp || !mp || sp === mp) return;
    if (sp.style.left === '-10000px' && mp.style.width === '100%') { fitAncestors(main); return; }
    clearLayout();
    fitAncestors(main);
    if (getComputedStyle(root).position === 'static') setStyle(root, { position: 'relative' });
    setStyle(root, { overflow: 'hidden' });
    setStyle(sp, {
      position: 'absolute', left: '-10000px', top: '0', width: '400px', height: '2000px',
      maxWidth: 'none', flex: 'none'
    });
    setStyle(mp, {
      flex: '1 1 100%', width: '100%', maxWidth: '100%', minWidth: '0', gridColumn: '1 / -1'
    });
    // Hide the narrow icon rail (Chats / Status / Channels) of the new WhatsApp Web.
    for (const c of Array.from(root.children)) {
      if (c === mp) break;
      if (c === sp) continue;
      const w = c.getBoundingClientRect().width;
      if (w > 0 && w <= 90) setStyle(c, { display: 'none' });
    }
  }

  let lastState = '';
  let lastPost = 0;
  let busy = false;
  let busySince = 0;
  // Passes that never finished. Each one is given up after PUBLISH_STUCK_MS, so a hang anywhere in
  // publish() can't stop the chat list for good; the count goes to Copy Diagnostic Info.
  let publishStalls = 0;
  const PUBLISH_STUCK_MS = 20000;
  // Sent even when nothing changed, so the app can tell a quiet list from a stuck one.
  const HEARTBEAT_MS = 30000;
  // While searching, #pane-side shows search results; publish() sends nothing between search()
  // and clearSearch() so they aren't taken for the chat list.
  let searching = false;
  async function publish() {
    if (searching) return;
    if (busy) {
      if (Date.now() - busySince < PUBLISH_STUCK_MS) return;
      publishStalls++;
    }
    busy = true;
    const pass = busySince = Date.now();
    try {
      applyLayout();
      const loggedIn = !!qk('sidePanel');
      const rows = chatRows();
      const chats = [];
      for (const r of rows) {
        const title = rowTitle(r);
        const id = rowKey(r);
        // The virtualized list can show a row twice; different chats with the same name stay separate.
        if (!title || chats.some((c) => (id ? c.id === id : !c.id && c.title === title))) continue;
        const img = qk('avatarImage', r);
        chats.push({
          id: id,
          title: title,
          avatar: await avatarURL(img && img.src),
          pinned: rowPinned(r),
          unread: rowUnread(r)
        });
        if (chats.length >= 30) break;
      }
      const state = { type: 'state', loggedIn: loggedIn && !!qk('sidePanel'), compact: compact,
                      current: currentTitle(rows), currentId: currentKey(rows), chats: chats,
                      listEmpty: !chats.length && listEmpty(rows), publishStalls: publishStalls };
      const json = JSON.stringify(state);
      // A search may have started while avatars loaded, or this pass was given up and a newer one runs.
      if (searching || pass !== busySince) return;
      if (json !== lastState || Date.now() - lastPost > HEARTBEAT_MS) {
        lastState = json;
        lastPost = Date.now();
        post(state);
      }
    } catch (e) {
    } finally { if (pass === busySince) busy = false; }
  }
  setInterval(publish, 1500);
  // Report the login → chats transition right away, so raw WhatsApp Web doesn't flash while
  // publish() waits for avatars.
  let lastLogin = '';
  // The sign-in screen shows a "Download WhatsApp for Mac" card above the QR code. Found by its
  // illustration's icon name (same in every language). The card is the outermost ancestor that is
  // still card-sized and doesn't hold the QR code, so it is found before the QR code exists too.
  // A MutationObserver hides it as soon as it is inserted, before it is painted.
  function hideMacAppPromo() {
    const title = [...document.querySelectorAll('svg > title')]
      .find((t) => t.textContent === 'wds-ill-laptop-calling');
    if (!title) return;
    const qrEl = qk('qrCode');
    let card = null;
    for (let x = title.parentElement; x && x !== document.body; x = x.parentElement) {
      if ((qrEl && x.contains(qrEl)) || x.getBoundingClientRect().height > 220) break;
      card = x;
    }
    if (card && card.style.display !== 'none') card.style.display = 'none';
  }
  new MutationObserver(() => {
    if (!qk('sidePanel')) hideMacAppPromo();
  }).observe(document, { childList: true, subtree: true });
  setInterval(() => {
    const on = !!qk('sidePanel');
    const qr = !on && !!qk('qrCode');
    if (qr) hideMacAppPromo();
    const key = on + '/' + qr;
    if (key !== lastLogin) { lastLogin = key; post({ type: 'login', loggedIn: on, qr: qr }); }
  }, 100);

  let lastStartup = '';
  setInterval(() => {
    if (qk('sidePanel') || qk('qrCode')) { lastStartup = ''; return; }
    let percent = null;
    const bar = qk('startupProgress');
    if (bar) {
      const now = bar.tagName === 'PROGRESS' ? bar.value : parseFloat(bar.getAttribute('aria-valuenow'));
      const max = bar.tagName === 'PROGRESS' ? bar.max : parseFloat(bar.getAttribute('aria-valuemax') || '100');
      if (isFinite(now) && isFinite(max) && max > 0) percent = Math.round(now / max * 100);
    }
    const text = ((document.body && document.body.innerText) || '').trim().slice(0, 200);
    const key = percent + '|' + text;
    if (key !== lastStartup) { lastStartup = key; post({ type: 'startup', percent: percent, text: text }); }
  }, 500);

  function fire(el) {
    for (const t of ['mousedown', 'mouseup', 'click']) {
      el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window }));
    }
  }

  // Open by ID so two chats with the same name don't mix up; falls back to the title.
  async function openByKey(key, title) {
    if (!key) return openByTitle(title);
    if (currentKey(chatRows()) === key) return 'ok';
    const row = chatRows().find((r) => rowKey(r) === key);
    if (!row) return openByTitle(title);
    fire(titleSpan(row) || row);
    const ok = await waitFor(() => currentKey(chatRows()) === key, 4000);
    if (!ok) return 'not-opened';
    applyLayout();
    const box = await waitFor(composer, 2000);
    if (box) box.focus();
    publish();
    return 'ok';
  }

  async function openByTitle(title) {
    if (chatMatches(title) && currentTitle(chatRows()) === title) return 'ok';
    const row = chatRows().find((r) => rowTitle(r) === title);
    if (!row) return 'not-found';
    fire(titleSpan(row) || row);
    const ok = await waitFor(() => chatMatches(title), 4000);
    if (!ok) return 'not-opened';
    applyLayout();
    const box = await waitFor(composer, 2000);
    if (box) box.focus();
    publish();
    return 'ok';
  }

  // Live findings (2026-11, Turkish account; the search box's English label 2026-12): the search box is a
  // React-controlled <input>; aria-rowcount is unreliable (0 seen with results); contact rows
  // have no [aria-selected]. While the page is hidden (popover closed) rAF doesn't fire and
  // WhatsApp doesn't filter, so search returns 'not-visible'.
  const SEARCH_STABLE_MS = 300, SEARCH_MAX_MS = 3000, SEARCH_CAP = 30, SEARCH_BEFORE_STABLE_MS = 200;
  const SEC_CONTACTS = ['kişiler', 'contacts'];
  const SEC_MESSAGES = ['mesajlar', 'messages'];
  const SEC_CHATS = ['sohbetler', 'chats', 'ortak gruplar', 'groups in common'];
  let searchGen = 0;

  const searchBox = () => qk('searchBox');
  const isInput = (el) => el.tagName === 'INPUT' || el.tagName === 'TEXTAREA';
  const boxValue = (el) => isInput(el) ? el.value : textOf(el);
  // The native setter bypasses React's value tracker and needs no focus, so the composer keeps
  // its caret.
  function setBoxValue(el, value) {
    const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
    el.dispatchEvent(new InputEvent('input', {
      bubbles: true, inputType: value ? 'insertText' : 'deleteContentBackward', data: value || null
    }));
  }
  const paneRows = () => { const pane = qk('chatPane'); return pane ? qak('chatRow', pane) : []; };
  const headerRows = () => paneRows().map((r) => qk('sectionHeader', r)).filter(Boolean);
  const normalList = () => !headerRows().length && paneRows().length > 0;
  const rendering = () => Promise.race([
    new Promise((r) => requestAnimationFrame(() => r(true))), sleep(300).then(() => false)
  ]);
  function resultsSignature() {
    const pane = qk('chatPane');
    if (!pane) return 'none';
    const rows = chatRows();
    return rows.length + '/' + rows.map((r) => {
      const h = qk('sectionHeader', r);
      if (h) return '#' + textOf(h);
      return rowTitle(r) + ':' + qak('textHighlight', r).length;
    }).join('|') + '/' + (qk('listGrid', pane) ? 'g' : '-');
  }
  const SEARCH_LABELS = ['arama sonuçları.', 'arama sonuçları', 'search results.', 'search results'];
  const listTitles = () => chatRows().filter((r) => !qk('sectionHeader', r)).map(rowTitle);
  // Plain equality isn't enough: the virtualized list can drop the last row when a header is
  // prepended.
  function contiguousRun(cur, before) {
    if (cur.length > before.length) return false;
    for (let i = 0; i + cur.length <= before.length; i++) {
      let ok = true;
      for (let j = 0; j < cur.length; j++) if (before[i + j] !== cur[j]) { ok = false; break; }
      if (ok) return true;
    }
    return false;
  }
  // Have real results arrived? Live traces: 47–75 ms after typing, the grid is labelled
  // "Search results." but its rows are the old list minus the last row, pushed out by the
  // prepended "Chats" header. Those rows can't be told apart from real results, which arrive
  // at 547–604 ms. Rule (titles only, highlights ignored):
  // - grid gone and no rows → landed (no results);
  // - no search label → not landed;
  // - titles are a contiguous run of before, at least before.length − 1 long → not landed.
  // Cost (the safe side): a real result equal to before, or one row short, gives 'not-settled'.
  function landedStep(st, frame) {
    if (!frame.grid) return frame.rows === 0;
    if (!SEARCH_LABELS.includes(norm(frame.label))) return false;
    const t = frame.titles;
    return !(t.length >= st.before.length - 1 && contiguousRun(t, st.before));
  }
  function searchLanded(st) {
    const pane = qk('chatPane');
    if (!pane) return false;
    const grid = qk('listGrid', pane);
    return landedStep(st, {
      grid: !!grid, rows: qak('chatRow', pane).length,
      label: grid ? grid.getAttribute('aria-label') : '', titles: listTitles()
    });
  }
  const resultTitle = (row) => {
    const t = qk('resultTitle', row);
    return t ? (t.getAttribute('title') || '').trim() : rowTitle(row);
  };
  const isMessageHit = (row, section) =>
    !!qk('messageHit', row) || SEC_MESSAGES.includes(section);
  function resultRows() {
    let section = '', label = '';
    const out = [];
    for (const r of chatRows()) {
      const h = qk('sectionHeader', r);
      if (h) { label = textOf(h); section = norm(label); continue; }
      if (isMessageHit(r, section)) continue;
      const title = resultTitle(r);
      if (!title) continue;
      const known = SEC_CONTACTS.includes(section) || SEC_CHATS.includes(section);
      const contact = SEC_CONTACTS.includes(section) || (!known && !qk('selectionMarker', r));
      out.push({ row: r, title: title, label: label, kind: contact ? 'contact' : 'chat' });
    }
    return out;
  }

  async function search(query) {
    const gen = ++searchGen;
    const stale = () => gen !== searchGen;
    const done = (status, results) => ({ status: stale() ? 'superseded' : status, results: stale() ? [] : (results || []) });
    query = String(query == null ? '' : query);

    const box = searchBox();
    if (!box) return done('no-search-box');
    if (!(await rendering())) return done('not-visible');
    if (stale()) return done('superseded');
    searching = true;

    if (boxValue(box)) {
      if (isInput(box)) setBoxValue(box, '');
      await waitFor(() => stale() || normalList(), 1500);
      if (stale()) return done('superseded');
    }
    const pane = qk('chatPane');
    if (pane) pane.scrollTop = 0; // virtualized: keep the section headers in the rendered range
    if (!(await rendering())) return done('not-visible');
    if (stale()) return done('superseded');
    // After clearing, rows animate into place for ~125 ms; a snapshot taken midway wouldn't match
    // the stale frame and would count as landed. Wait until the order holds.
    let order = JSON.stringify(listTitles()), orderSince = Date.now();
    const orderT0 = Date.now();
    while (Date.now() - orderSince < SEARCH_BEFORE_STABLE_MS && Date.now() - orderT0 < 1500) {
      await sleep(25);
      if (stale()) return done('superseded');
      const o = JSON.stringify(listTitles());
      if (o !== order) { order = o; orderSince = Date.now(); }
    }
    const landing = { before: listTitles() };

    // Type without focus. Not execCommand: on an unfocused element it would type into the active
    // one (the composer). A paste event is the fallback.
    if (stale()) return done('superseded');
    if (isInput(box)) setBoxValue(box, query);
    await sleep(50);
    if (stale()) return done('superseded');
    if (boxValue(box) !== query) {
      if (isInput(box)) setBoxValue(box, '');
      const dt = new DataTransfer();
      dt.setData('text/plain', query);
      box.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }));
      await sleep(100);
      if (stale()) return done('superseded');
      if (boxValue(box) !== query) return done('not-inserted');
    }

    const t0 = Date.now();
    let last = null, since = t0;
    let settled = false;
    while (Date.now() - t0 < SEARCH_MAX_MS) {
      await sleep(50);
      if (stale()) return done('superseded');
      if (!searchLanded(landing)) { last = null; continue; }
      const s = resultsSignature();
      if (s !== last) { last = s; since = Date.now(); }
      if (Date.now() - since >= SEARCH_STABLE_MS) { settled = true; break; }
    }
    if (!settled) return done('not-settled');

    const results = [];
    for (const x of resultRows()) {
      if (results.some((r) => r.title === x.title)) continue;
      const img = qk('avatarImage', x.row);
      const sec = qk('resultSubtitle', x.row);
      const subtitle = sec ? textOf(sec).replace(/[‪-‮]/g, '').replace(/\s+/g, ' ').trim() : '';
      results.push({ title: x.title, avatar: await avatarURL(img && img.src),
                     subtitle: subtitle || x.label, kind: x.kind });
      if (stale()) return done('superseded');
      if (results.length >= SEARCH_CAP) break;
    }
    return done('ok', results);
  }

  async function openSearchResult(title) {
    const hit = resultRows().find((x) => x.title === title);
    if (!hit) return 'not-found';
    fire(qk('resultTitle', hit.row) || titleSpan(hit.row) || hit.row);
    const ok = await waitFor(() => headerNames().includes(norm(title)), 4000);
    if (!ok) return 'not-opened';
    applyLayout();
    return 'ok';
  }

  async function clearSearch() {
    searchGen++;
    const box = searchBox();
    if (box && boxValue(box) && isInput(box)) setBoxValue(box, '');
    const gen = searchGen;
    await waitFor(() => gen !== searchGen || normalList(), 1500);
    if (gen === searchGen) {
      searching = false;
      lastState = '';
      publish();
    }
    return true;
  }

  const isReadMore = (el) => SEL.readMore.some((s) => {
    try { return el.matches(s); } catch (e) { return false; }
  });
  // Emojis are <img alt="😀">; innerText skips them. The "Read more" label isn't part of a text.
  function textOf(el) {
    let out = '';
    const walk = (n) => {
      if (n.nodeType === 3) { out += n.nodeValue; return; }
      if (n.nodeType !== 1) return;
      if (isReadMore(n)) return;
      if (n.tagName === 'IMG') { out += n.getAttribute('alt') || ''; return; }
      const tag = n.tagName.toLowerCase();
      if (tag === 'svg' || tag === 'title' || tag === 'style' || tag === 'script') return;
      if (n.tagName === 'BR') { out += '\n'; return; }
      for (const c of n.childNodes) walk(c);
    };
    walk(el);
    return out.replace(/[\u200b-\u200f\u2060\ufeff]/g, '')
              .replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  }

  function msgStatus(meta) {
    const el = meta && qk('messageStatus', meta);
    if (!el) return '';
    // Read only the label: WhatsApp's icon names mislead (delivered messages use "wds-ic-read" too).
    // Lowercasing the Turkish capital dotted I adds a combining dot, so strip diacritics first.
    const l = (el.getAttribute('aria-label') || '')
      .normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    if (/\bread\b|okundu|goruldu/.test(l)) return 'read';
    if (/deliver|teslim|iletildi/.test(l)) return 'delivered';
    if (/pending|bekl/.test(l)) return 'pending';
    return 'sent';
  }

  function mediaKind(box) {
    if (qk('mediaDocument', box)) return 'document';
    if (qk('mediaAudio', box)) return 'audio';
    if (qk('mediaVideo', box)) return 'video';
    if (qk('mediaPhoto', box)) return 'photo';
    if (qk('mediaSticker', box)) return 'sticker';
    return 'message';
  }

  // WhatsApp only renders ~10 rows around the viewport; the others keep their data-id but their
  // bubbles are emptied (live, 2026-11). Filled rows are cached and published while emptied. A row
  // removed from the page (a deleted message) isn't read from the cache.
  const rowCache = new Map();
  let rowCacheChat = null;
  const ROW_CACHE_MAX = 2000;

  // Long texts the user opened with "Read more": id -> { cut, text, more, box, meta }. WhatsApp cuts the text
  // again when it empties and refills the row, so the opened text is kept while the page shows the same cut
  // text. An edit past the cut leaves the cut text as it was: then the text is cut again in the same bubble,
  // or the "Edited" label appears next to the time. (A second edit of an emptied row isn't noticed.)
  const opened = new Map();
  const metaText = (box) => { const m = qk('messageMeta', box); return m ? textOf(m) : ''; };
  function openedText(id, text, box) {
    const o = opened.get(id);
    if (!o || o.meta !== metaText(box)) return null;
    if (text === o.text) return o;
    return text === o.cut && o.box.deref() !== box ? o : null;
  }
  const readMoreButton = (box) => qak('readMore', box).find((b) => !within(b, 'quotedMessage')) || null;
  function bodyText(box) {
    for (const t of qak('messageText', box)) {
      if (within(t, 'quotedMessage')) continue;
      const text = textOf(t);
      if (text) return text;
    }
    return '';
  }

  // The corner button holds one image per different emoji and, when more people reacted, their number.
  // `textContent` leaves the images' alt text out: a keycap emoji has a digit in it.
  function readReactions(row) {
    const bubble = qk('reactionBubble', row);
    if (!bubble) return {};
    const emoji = Array.from(bubble.querySelectorAll('img[alt]')).map((i) => i.getAttribute('alt')).filter(Boolean);
    if (!emoji.length) return {};
    const number = parseInt(bubble.textContent.replace(/\D/g, ''), 10);
    return { reactions: Array.from(new Set(emoji)), reactionCount: number || emoji.length };
  }

  const reactedWhileEmpty = new WeakSet();
  function readMessages(chat) {
    const main = qk('mainPanel');
    if (!main) return [];
    if (chat !== rowCacheChat) { rowCache.clear(); opened.clear(); fillTries.clear(); rowCacheChat = chat; history = []; olderLoaded = false; tailHoldUntil = 0; }
    const items = [];
    let index = 0;
    for (const row of qak('messageRow', main)) {
      index++;
      const idEl = qk('messageID', row);
      const dataId = idEl && idEl.getAttribute('data-id');
      const id = dataId || ('row-' + index + '-' + textOf(row).slice(0, 24));
      // Albums have no msg-container; the album counts as the bubble (otherwise its times look like system rows).
      const box = qk('messageContainer', row) || qk('messageAlbum', row);
      const reacted = !box && !!qk('reactionBubble', row); // sits outside the bubble, so it may outlive it
      if (!box && dataId && rowCache.has(dataId)) {
        const item = rowCache.get(dataId);
        // Rows that lose the button together with the bubble keep the cached reactions; if it was still there
        // on the empty row and goes later, the reactions were taken back.
        if (reacted) { Object.assign(item, readReactions(row)); reactedWhileEmpty.add(item); }
        else if (reactedWhileEmpty.delete(item)) { delete item.reactions; delete item.reactionCount; }
        items.push(item);
        continue;
      }
      if (reacted) continue; // a message not read yet, not a notice
      if (!box) {
        // Short notices only; long ones (encryption, business, username) are skipped. Day separators are
        // built in Swift from each message's date (DayDivider): WhatsApp no longer draws them as rows.
        const t = textOf(row);
        // Keyed by text, not position: rows prepended above would otherwise give every divider a new ID.
        if (t && t.length <= 24 && !/\s.*\s.*\s/.test(t)) items.push({ id: dataId || ('sys-' + t), kind: 'system', text: t });
        continue;
      }
      const meta = qk('messageMeta', box);
      const status = msgStatus(meta);
      // In albums the tail and sender name may sit outside the album box, in the row.
      const scope = qk('messageContainer', row) ? box : row;
      const out = !!qk('outgoingTail', scope) || status !== '';
      const pre = qk('prePlainText', box);
      let time = '', day = '';
      if (pre) {
        // "[09:38, 17.11.2026] Name: " (the date part follows the page's locale; Swift parses it).
        const m = (pre.getAttribute('data-pre-plain-text') || '').match(/^\[([^,\]]+)(?:,\s*([^\]]+))?/);
        if (m) { time = m[1].trim(); day = (m[2] || '').trim(); }
      }
      if (!time && meta) time = textOf(meta);
      // WhatsApp adds the author element only in groups.
      const author = qak('messageAuthor', scope).find((a) => !within(a, 'quotedMessage'));
      const sender = author ? textOf(author) : '';
      let text = bodyText(box);
      let more = !!(dataId && text && readMoreButton(box));
      if (more) {
        const o = openedText(dataId, text, box);
        if (o) { text = o.text; more = o.more; } else opened.delete(dataId); // edited since
      }
      const quoteBox = qk('quotedMessage', box);
      const quoted = quoteBox && qk('messageText', quoteBox);
      const item = {
        id: id, kind: 'msg', out: out, text: text, placeholder: text ? '' : mediaKind(box),
        media: !text, more: more, time: time, day: day, sender: out ? '' : sender,
        quote: quoted ? textOf(quoted) : '', status: status
      };
      try {
        const m = window.__wbMedia && window.__wbMedia.describe(box, !!text);
        if (m) Object.assign(item, m);
      } catch (e) {}
      Object.assign(item, readReactions(row));
      const call = text ? null : qk('callTitle', box); // a notice, though WhatsApp draws it in a bubble
      if (call) Object.assign(item, { kind: 'system', media: false, text: [textOf(call), time].filter(Boolean).join(' · ') });
      if (dataId) {
        rowCache.delete(dataId); // most recently seen goes last; the oldest are dropped
        rowCache.set(dataId, item);
        if (rowCache.size > ROW_CACHE_MAX) rowCache.delete(rowCache.keys().next().value);
      }
      items.push(item);
    }
    return mergeWindow(items);
  }

  // WhatsApp keeps only ~100 rows in the page and drops rows from the far end as it loads more (live,
  // 2026-11): scrolled to the top for older messages the newest rows go, scrolled back down the older
  // ones go. Rows that left the page are kept from the last published list, so the list only grows:
  // older rows once loadOlder has run, newer rows while a scroll for loadOlder or media is running.
  // Outside those, a row missing from the page was deleted and is dropped. If loadOlder gives up waiting
  // for the newest rows, they are kept a while longer (tailHoldUntil); a newest row deleted during the
  // load stays that long too.
  // The list holds at most ROW_CACHE_MAX rows (a full re-publish each time); loadOlder stops there.
  let history = [];
  let olderLoaded = false;
  let tailHoldUntil = 0;
  const TAIL_HOLD_MS = 30000;
  function mergeWindow(items) {
    const pos = new Map(history.map((it, i) => [it.id, i]));
    const first = items.find((it) => pos.has(it.id));
    const last = [...items].reverse().find((it) => pos.has(it.id));
    if (!first) { history = items.slice(); return items; }
    const shown = new Set(items.map((it) => it.id));
    const keep = (it) => !shown.has(it.id);
    const head = olderLoaded ? history.slice(0, pos.get(first.id)).filter(keep) : [];
    const holding = scrollLock.busy > 0 || Date.now() < tailHoldUntil;
    const tail = holding ? history.slice(pos.get(last.id) + 1).filter(keep) : [];
    if (!tail.length) tailHoldUntil = 0;
    // Kept rows go right after the last known page row: rows below it on the page are newer (just arrived).
    const cut = items.indexOf(last) + 1;
    const merged = head.concat(items.slice(0, cut), tail, items.slice(cut));
    history = merged.length > ROW_CACHE_MAX ? merged.slice(merged.length - ROW_CACHE_MAX) : merged;
    return history;
  }

  // Returning to a chat renders only the latest messages; scrolling the box to the top loads older
  // ones (live: ~400 ms, 7–20 rows each). Wait for the count to grow, then scroll back to the
  // bottom so new messages stay rendered.
  function messageScroller(main) {
    const sc = qk('messageScroller');
    if (sc) return sc;
    let el = qk('messageRow', main);
    while (el && el !== main) {
      const cs = getComputedStyle(el);
      if ((cs.overflowY === 'auto' || cs.overflowY === 'scroll') && el.scrollHeight > el.clientHeight) return el;
      el = el.parentElement;
    }
    return null;
  }

  // Scroll each empty, uncached row into view so it fills, then read it. Each scroll fills ~10 rows;
  // a row that never fills (a system notice) is tried once.
  async function fillUncached(main, same) {
    const tried = new Set();
    for (let i = 0; i < 60 && same(); i++) {
      const missing = (qak('messageRow', main) || []).find((r) => {
        const d = qk('messageID', r);
        const id = d && d.getAttribute('data-id');
        return id && !tried.has(id) && !rowCache.has(id) && !qk('messageContainer', r);
      });
      if (!missing) return;
      tried.add(qk('messageID', missing).getAttribute('data-id'));
      missing.scrollIntoView({ block: 'start' });
      await sleep(250);
      publishMessages();
    }
  }

  // loadOlder and the media actions scroll the same box, so they run one at a time (shared by both scripts).
  const scrollLock = window.__wbScrollLock || (window.__wbScrollLock = { tail: Promise.resolve(), busy: 0 });
  function locked(fn) {
    const run = scrollLock.tail.then(fn, fn);
    scrollLock.busy = (scrollLock.busy || 0) + 1;
    scrollLock.tail = run.then(() => {}, () => {}).then(() => { scrollLock.busy--; });
    return run;
  }

  const pageRowId = (r) => { const d = r && qk('messageID', r); return d ? d.getAttribute('data-id') : null; };
  const pageRowIds = (main) => qak('messageRow', main).map(pageRowId).filter(Boolean);

  // Stay in the lock until the newest row is back, so the list keeps it the whole time. WhatsApp brings
  // the newer rows back in steps, so keep scrolling to the bottom.
  async function backToBottom(main, sc, same, lastBefore) {
    sc.scrollTop = sc.scrollHeight;
    const back = !lastBefore || await waitFor(() => {
      if (!same() || pageRowIds(main).includes(lastBefore)) return true;
      sc.scrollTop = sc.scrollHeight;
      return false;
    }, 6000);
    // Slow network, or the newest row was deleted: keep the newer rows after the lock is released.
    if (!back && same()) tailHoldUntil = Date.now() + TAIL_HOLD_MS;
  }

  // Presses WhatsApp's "Read more" on a long message: once for the next part, or (all) until the whole text
  // is there. The row may be emptied (off the page's screen) or, after loadOlder, dropped from the page;
  // both are brought back by scrolling.
  function readMore(id, all) {
    // Taken before waiting for the lock: the chat may change in the meantime.
    const main = qk('mainPanel');
    const chat = headerNames()[0] || '';
    return locked(() => readMoreNow(main, chat, String(id).replace(/#\d+$/, ''), all));
  }
  async function readMoreNow(main, chat, id, all) {
    if (!main) return { status: 'no-chat' };
    const sc = messageScroller(main);
    const same = () => qk('mainPanel') === main && (headerNames()[0] || '') === chat;
    const row = () => qak('messageRow', main).find((r) => pageRowId(r) === id);
    const box = () => { const r = row(); return r ? qk('messageContainer', r) || qk('messageAlbum', r) : null; };
    if (!same()) return { status: 'chat-changed' };
    if (!row() && !history.some((it) => it.id === id)) return { status: 'not-found' };
    const lastBefore = pageRowIds(main).pop();
    try {
      if (sc && !box()) {
        if (!row()) await waitFor(() => { if (!same() || row()) return true; sc.scrollTop = 0; return false; }, 5000);
        if (same() && row()) { row().scrollIntoView({ block: 'center' }); await waitFor(() => !same() || box(), 2000); }
      }
      if (!same()) return { status: 'chat-changed' };
      if (!box()) return { status: 'not-found' };
      let text = bodyText(box());
      const before = openedText(id, text, box());
      const cut = before ? before.cut : text;
      const shown = before ? before.text : text;
      for (let i = 0; i < 40; i++) {
        const button = box() && readMoreButton(box());
        if (!button || (!all && text.length > shown.length)) break;
        const last = text;
        fire(button);
        await waitFor(() => !same() || !box() || !readMoreButton(box()) || bodyText(box()) !== last, 3000);
        if (!same()) return { status: 'chat-changed' };
        if (!box()) return { status: 'not-found' };
        text = bodyText(box());
        if (text === last && readMoreButton(box())) return { status: 'no-change' };
      }
      opened.set(id, { cut: cut, text: text, more: !!readMoreButton(box()), box: new WeakRef(box()), meta: metaText(box()) });
      publishMessages();
      return { status: 'ok', text: text };
    } finally {
      // Also when nothing was scrolled: the bubble grew, and new messages only render near the bottom.
      if (sc && same()) await backToBottom(main, sc, same, lastBefore);
    }
  }

  // Runs fn with a message's row on the page. The newest rows are off the page while loadOlder runs, and older
  // ones after it, although the list still shows them. Returns null for a message the list doesn't have either.
  function withRowBack(id, fn) {
    const main = qk('mainPanel');
    // Just after a chat switch the list is still the old chat's.
    if (!main || currentTitle(paneRows()) !== rowCacheChat || !history.some((it) => it.id === id)) return null;
    const chat = headerNames()[0] || '';
    return locked(async () => {
      const same = () => qk('mainPanel') === main && (headerNames()[0] || '') === chat;
      const row = () => qak('messageRow', main).find((r) => pageRowId(r) === id);
      const sc = same() && messageScroller(main);
      if (!sc) return fn();
      const lastBefore = pageRowIds(main).pop();
      const place = (x) => history.findIndex((it) => it.id === x);
      try {
        await waitFor(() => {
          if (!same() || row()) return true;
          const last = place(pageRowIds(main).pop());
          sc.scrollTop = last >= 0 && place(id) > last ? sc.scrollHeight : 0;
          return false;
        }, 10000);
        if (same() && row()) {
          row().scrollIntoView({ block: 'center' });
          await waitFor(() => !same() || !row() || qk('messageContainer', row()) || qk('messageAlbum', row()), 2000);
        }
        return await fn();
      } finally {
        if (same()) {
          // Wait only for the newest row; an older one may be gone from the page for good.
          const newest = place(lastBefore) === history.length - 1;
          if (!newest) tailHoldUntil = Date.now() + TAIL_HOLD_MS;
          await backToBottom(main, sc, same, newest ? lastBefore : null);
        }
      }
    });
  }

  const loadOlder = () => locked(loadOlderNow);
  async function loadOlderNow() {
    const main = qk('mainPanel');
    const sc = main && messageScroller(main);
    if (!sc) return { status: 'no-scroller' };
    const chat = headerNames()[0] || '';
    const same = () => qk('mainPanel') === main && (headerNames()[0] || '') === chat;
    // The page holds a window of rows: scrolled up, WhatsApp first brings back rows it dropped earlier, so
    // keep scrolling to the top until a row the list hasn't seen appears (not until the count grows).
    const rowIds = () => pageRowIds(main);
    const lastBefore = rowIds().pop();
    publishMessages();
    if (history.length >= ROW_CACHE_MAX) return { status: 'limit' };
    const known = new Set(history.map((it) => it.id));
    olderLoaded = true;
    const grew = await waitFor(() => {
      if (!same() || rowIds().some((id) => !known.has(id))) return true;
      sc.scrollTop = 0;
      return false;
    }, 5000);
    if (!same()) return { status: 'chat-changed' };
    if (grew) await sleep(300); // WhatsApp adds rows in batches
    await fillUncached(main, same);
    publishMessages();
    await backToBottom(main, sc, same, lastBefore);
    const added = history.filter((it) => it.kind === 'msg' && !known.has(it.id)).length;
    if (added > 0) return { status: 'ok', added: added };
    // Just under the limit the trim can cut every new message (a date divider may survive): that's the limit, not the start.
    if (history.length >= ROW_CACHE_MAX) return { status: 'limit' };
    // Chats whose older history is only on the phone show a notice above the rows. Text inside rows
    // isn't counted, so an ordinary message can't trigger it.
    const notice = Array.from(sc.querySelectorAll('div, span, button')).find((e) =>
      e.children.length === 0 && !e.closest('[role="row"]') &&
      /eski mesaj|older messages/i.test(e.textContent || ''));
    return { status: 'start', phoneOnly: !!notice };
  }

  // WhatsApp doesn't scroll to messages that arrive while the chat is unread (also your own, sent from the phone),
  // and a row below the screen stays empty or isn't added at all. Nobody scrolls the hidden page, so while the
  // popover is open it is brought back to the bottom and the rows skipped on the way are filled.
  const fillTries = new Map(); // row id -> tries; a notice never fills
  const FILL_TRIES_MAX = 3;
  let catchingUp = false;
  let caughtUpAt = 0;
  const CATCH_UP_PAUSE_MS = 2000; // between runs, in case the page can't get to the bottom
  // Scrolling would close a menu or viewer that a reply, reaction or download is using.
  const pageInUse = () => scrollLock.rows > 0 || !!document.querySelector('[role="menu"], [role="dialog"]');
  const offBottom = (sc) => sc.scrollHeight - sc.scrollTop - sc.clientHeight > 40;
  // The first empty row below one that was read. Empty rows above those are older messages (loadOlder).
  function skippedRow(main) {
    let known = false;
    for (const row of qak('messageRow', main)) {
      const id = pageRowId(row);
      if (!id) continue;
      if (rowCache.has(id)) { known = true; continue; }
      if (known && (fillTries.get(id) || 0) < FILL_TRIES_MAX && !textOf(row)
          && !qk('messageContainer', row) && !qk('messageAlbum', row)) return row;
    }
    return null;
  }
  function catchUp() {
    if (!active || catchingUp || scrollLock.busy > 0 || Date.now() - caughtUpAt < CATCH_UP_PAUSE_MS || pageInUse()) return;
    const main = qk('mainPanel');
    const sc = main && messageScroller(main);
    if (!sc || (!offBottom(sc) && !skippedRow(main))) return;
    const chat = headerNames()[0] || '';
    const same = () => active && !pageInUse() && qk('mainPanel') === main && (headerNames()[0] || '') === chat;
    catchingUp = true;
    olderLoaded = true; // going down can drop the oldest rows from the page; the list keeps them
    locked(async () => {
      // Done once the bottom has stayed the bottom for a second: the page adds held-back rows in steps.
      for (let i = 0, still = 0; i < 60 && still < 4 && same(); i++) {
        const row = skippedRow(main);
        still = row || offBottom(sc) ? 0 : still + 1;
        if (row) {
          const id = pageRowId(row);
          fillTries.set(id, (fillTries.get(id) || 0) + 1);
          row.scrollIntoView({ block: 'start' });
        } else if (offBottom(sc)) {
          sc.scrollTop = sc.scrollHeight;
        }
        await sleep(250);
        publishMessages();
      }
      if (same()) sc.scrollTop = sc.scrollHeight;
    }).catch(() => {}).then(() => { catchingUp = false; caughtUpAt = Date.now(); scheduleMessages(); });
  }

  let lastMsgs = '';
  let msgTimer = null;
  function publishMessages() {
    msgTimer = null;
    try {
      const rows = paneRows();
      const chat = currentTitle(rows);
      const items = readMessages(chat);
      catchUp();
      const json = JSON.stringify([chat, items]);
      if (json === lastMsgs) return;
      lastMsgs = json;
      post({ type: 'messages', chat: chat, items: items });
    } catch (e) {}
  }
  const scheduleMessages = () => { if (!msgTimer) msgTimer = setTimeout(publishMessages, 150); };
  // Observe only the open chat; #main is replaced on a chat switch, so move the observer.
  const msgObserver = new MutationObserver(scheduleMessages);
  let watchedMain = null;
  setInterval(() => {
    const main = qk('mainPanel');
    if (main !== watchedMain) {
      msgObserver.disconnect();
      watchedMain = main;
      if (main) msgObserver.observe(main, {
        subtree: true, childList: true, characterData: true, attributes: true,
        attributeFilter: ['aria-label', 'data-id', 'src']
      });
      scheduleMessages();
    }
  }, 500);
  setInterval(publishMessages, 3000);

  // Write into the open chat (only on an exact title match) and send. insertText needs the page to
  // have keyboard focus; submitText doesn't.
  function clearBox(box) {
    if (!box || !textOf(box)) return;
    box.focus();
    document.execCommand('selectAll');
    document.execCommand('delete');
  }
  const guard = (title) => {
    const mi = matchInfo(title);
    return mi.ok ? '' : 'wrong-chat header=' + mi.header + ' selection=' + mi.selection;
  };

  function typeLines(text) {
    String(text).split('\n').forEach((line, i) => {
      if (i > 0) document.execCommand('insertLineBreak');
      if (line) document.execCommand('insertText', false, line);
    });
  }

  // @mentions (live 2026-11): typing "@word" in a group's composer opens WhatsApp's member list;
  // a space closes it, so only the first word of a name is typed. Clicking a member replaces
  // "@word" with a mention ("@Full Name", member ID in data-app-text-template) plus a space.
  const mentionItems = () => qak('mentionItem');
  const mentionName = (item) => textOf(qk('mentionName', item) || item);
  const chipCount = (box) => qak('mentionChip', box).length;
  const clickEl = (el) => ['mousedown', 'mouseup', 'click'].forEach((t) =>
    el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window })));

  // "@Ali" in "@Alibaba" is not a mention: the name must end at a non-letter, non-digit.
  // Marks and joiners count as part of the word too, matching Mentions.isWritten in Swift.
  const wordChar = /[\p{L}\p{N}\p{M}\u200c\u200d]/u;
  function mentionAt(text, name, from) {
    let i = text.indexOf('@' + name, from);
    while (i >= 0) {
      const cp = text.codePointAt(i + 1 + name.length);
      const next = cp === undefined ? '' : String.fromCodePoint(cp);
      if (!next || !wordChar.test(next)) return i;
      i = text.indexOf('@' + name, i + 1);
    }
    return -1;
  }

  // Plain and mention parts of the text, in order. At one position the longer name wins.
  function mentionParts(text, names) {
    const parts = [];
    let rest = String(text);
    while (rest) {
      let at = -1, who = '';
      for (const n of names) {
        const i = mentionAt(rest, n, 0);
        if (i >= 0 && (at < 0 || i < at || (i === at && n.length > who.length))) { at = i; who = n; }
      }
      if (at < 0) { parts.push({ text: rest }); break; }
      if (at > 0) parts.push({ text: rest.slice(0, at) });
      parts.push({ name: who });
      rest = rest.slice(at + 1 + who.length);
    }
    return parts;
  }

  async function pickMention(box, name) {
    const before = chipCount(box);
    // A list left from a lookup just before must close first, or its items get clicked (live).
    await waitFor(() => mentionItems().length === 0, 800);
    document.execCommand('insertText', false, '@' + String(name).split(/\s+/)[0]);
    await sleep(350); // let the list filter to this name
    const want = norm(name);
    const item = await waitFor(() => mentionItems().find((it) => norm(mentionName(it)) === want), 2000);
    if (!item) return false;
    clickEl(item);
    if (!(await waitFor(() => chipCount(box) > before, 1500))) return false;
    // Drop the space WhatsApp adds after the mention; the message's own text follows as written.
    if (/[  ]$/.test(String(box.innerText || '').replace(/\n+$/, ''))) document.execCommand('delete');
    return true;
  }

  // Lookups use the page composer, so they run one at a time and never during a send: `lookups`
  // chains them, and a send waits for it. A lookup that a newer one or a send overtook returns null
  // (Swift keeps the list it shows) instead of typing.
  let lookups = Promise.resolve();
  let lookupSeq = 0;
  let sendBusy = false;

  // Members of the open group whose name matches `query`, read from WhatsApp's own @ list. Only an
  // empty page composer is used (the real draft lives in the native composer), and it is emptied again.
  function mentionCandidates(title, query) {
    const mine = ++lookupSeq;
    const run = lookups.then(async () => {
      if (mine !== lookupSeq || sendBusy || guard(title)) return null;
      const box = composer();
      if (!box) return null;
      // A lookup cut short by a chat switch can leave its "@query" behind; never touch anything else.
      const left = textOf(box);
      if (left && !/^@\S*$/.test(left)) return null;
      if (left) clearBox(box);
      box.focus();
      document.execCommand('insertText', false, '@' + String(query || ''));
      // The list filters a moment after typing; reading at once returned the previous, unfiltered list (live).
      await sleep(350);
      const items = await waitFor(() => { const l = mentionItems(); return l.length ? l : null; }, 500);
      const names = (items || []).map((it) => mentionName(it).trim()).filter(Boolean);
      // Empty only the box this lookup typed into, in the chat it typed into.
      if (composer() === box && !guard(title)) clearBox(box);
      return Array.from(new Set(names)).slice(0, 8);
    });
    lookups = run.catch(() => null);
    return run;
  }

  // Busy from insert until submit ends, so no lookup types between them. The timer is a backstop
  // in case submit is never called.
  let busyTimer = null;
  function setSendBusy(on) {
    sendBusy = on;
    clearTimeout(busyTimer);
    if (on) busyTimer = setTimeout(() => { sendBusy = false; }, 15000);
  }

  // `guard` compares names, and two chats can share one. With a chat ID the selected row must be that chat;
  // when the row can't be read, nothing is sent.
  const guardChat = (title, key) => guard(title) || (key && currentKey(chatRows()) !== key ? 'wrong-chat' : '');

  async function insertText(title, text, mentions, key) {
    setSendBusy(true);
    await lookups; // a running lookup must not empty the box mid-send
    const outcome = await insertTextNow(title, text, mentions, key).catch(() => 'error');
    if (outcome !== 'inserted') setSendBusy(false);
    return outcome;
  }

  async function insertTextNow(title, text, mentions, key) {
    const bad = guardChat(title, key);
    if (bad) return bad;
    const box = await waitFor(composer, 3000);
    if (!box) return 'no-composer';
    clearBox(box); // don't mix with a leftover draft or send it twice
    box.focus();
    // Line breaks may become paragraphs in the editor, so compare ignoring whitespace.
    const squash = (v) => String(v || '').replace(/\s+/g, '');
    const want = squash(text);
    const inserted = () => squash(textOf(box)) === want;

    const names = (mentions || []).map(String).filter(Boolean);
    if (names.length) {
      // No paste fallback here: pasted text would turn every mention into plain "@Name" without notifying anyone.
      const parts = mentionParts(text, names);
      for (const p of parts) {
        if (p.name) {
          if (!(await pickMention(box, p.name))) { clearBox(box); return 'mention-not-found'; }
        } else {
          typeLines(p.text);
        }
      }
      const expected = parts.filter((p) => p.name).length;
      if (!(await waitFor(() => inserted() && chipCount(box) === expected, 800))) { clearBox(box); return 'not-inserted'; }
      const late = guardChat(title, key);
      if (late) { clearBox(box); return late; }
      return 'inserted';
    }

    typeLines(text);
    if (!(await waitFor(inserted, 600))) {
      clearBox(box);
      const dt = new DataTransfer();
      dt.setData('text/plain', String(text));
      box.dispatchEvent(new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true }));
      if (!(await waitFor(inserted, 800))) { clearBox(box); return 'not-inserted'; }
    }
    const late = guardChat(title, key);
    if (late) { clearBox(box); return late; }
    return 'inserted';
  }

  async function submitText(title, key) {
    const box = composer();
    const fail = (why) => { clearBox(box); return why; };
    if (!box || !textOf(box)) return 'no-text';
    const sendButton = () => qk('sendButton');
    const send = await waitFor(sendButton, 1500);
    const bad = guardChat(title, key);
    if (bad) return fail(bad);
    if (composer() !== box) return fail('composer-changed');
    if (send) {
      (send.closest('button') || send).click();
    } else {
      box.dispatchEvent(new KeyboardEvent('keydown', {
        key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true
      }));
    }
    return (await waitFor(() => !textOf(box), 2000)) ? 'ok' : fail('not-sent');
  }

  // Read receipts: WhatsApp Web marks messages read only while the page has focus. Focus is in
  // the SwiftUI composer, so while the popover is open the page is told it is focused and
  // visible. When it closes the real state returns, so background messages stay unread.
  let active = false;
  const realHasFocus = Document.prototype.hasFocus;
  document.hasFocus = function () { return active || realHasFocus.call(document); };
  try {
    const vis = Object.getOwnPropertyDescriptor(Document.prototype, 'visibilityState');
    const hid = Object.getOwnPropertyDescriptor(Document.prototype, 'hidden');
    Object.defineProperty(document, 'visibilityState', {
      configurable: true, get() { return active ? 'visible' : vis.get.call(document); }
    });
    Object.defineProperty(document, 'hidden', {
      configurable: true, get() { return active ? false : hid.get.call(document); }
    });
  } catch (e) {}
  // While the popover is closed, WhatsApp Web's own sounds play through WebAudio: a media element
  // showed up in macOS Now Playing as "(N) WhatsApp". Voice messages play normally while it's open.
  const sndBuffers = new Map();
  const liveMedia = new Set();
  // Sound -> when it ends. Like the element itself, a sound that is still playing isn't started again:
  // WhatsApp plays the chime twice for a missed call (the call and its message).
  const soundingUntil = new Map();
  let audioCtx = null;
  // A page rebuilt after the screen-off pause starts quiet: messages that arrived meanwhile load as
  // history and must not chime. Bellcote turns it off once the chat list is back.
  let quiet = !!window.__wbStartQuiet;
  async function playQuiet(el) {
    const src = el.currentSrc || el.src;
    if (!src || el.muted || Date.now() < (soundingUntil.get(src) || 0)) return;
    soundingUntil.set(src, Date.now() + 3000); // while it loads
    try {
      audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
      let buf = sndBuffers.get(src);
      if (!buf) {
        const data = await (await fetch(src)).arrayBuffer();
        buf = await audioCtx.decodeAudioData(data);
        if (sndBuffers.size > 20) sndBuffers.clear();
        sndBuffers.set(src, buf);
      }
      const node = audioCtx.createBufferSource();
      node.buffer = buf;
      const gain = audioCtx.createGain();
      gain.gain.value = typeof el.volume === 'number' ? el.volume : 1;
      node.connect(gain); gain.connect(audioCtx.destination);
      if (audioCtx.state === 'suspended') await audioCtx.resume();
      node.start(0);
      soundingUntil.set(src, Date.now() + buf.duration * 1000);
    } catch (e) { soundingUntil.delete(src); }
  }
  try {
    const realPlay = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function () {
      if (!active) { if (!quiet) playQuiet(this); return Promise.resolve(); }
      // Tracked so detached elements (new Audio()) can be stopped on close too.
      liveMedia.add(this);
      const drop = () => liveMedia.delete(this);
      this.addEventListener('ended', drop, { once: true });
      return realPlay.apply(this, arguments);
    };
  } catch (e) {}
  function pauseAllMedia() {
    try { document.querySelectorAll('audio, video').forEach((m) => { if (!m.paused) m.pause(); }); } catch (e) {}
    try { liveMedia.forEach((m) => { if (!m.paused) m.pause(); }); liveMedia.clear(); } catch (e) {}
  }
  function setActive(on) {
    on = !!on;
    if (on === active) return active;
    active = on;
    if (!on) pauseAllMedia(); // also clears the Now Playing entry
    document.dispatchEvent(new Event('visibilitychange'));
    window.dispatchEvent(new Event(on ? 'focus' : 'blur'));
    watchTyping(on);
    if (on) { fillTries.clear(); scheduleMessages(); }
    return active;
  }

  // Who is typing, read only while the popover is open. Sent apart from the chat list: that message carries
  // every avatar. A fixed interval rather than an observer, so a busy page can't raise the cost.
\#(typingParser)
  const TYPING_POLL_MS = 500;
  const TYPING_REPEAT_MS = 4000; // repeated while someone types; Swift drops it when the repeats stop
  let typingTimer = null;
  let lastTyping = '[]';
  let lastTypingPost = 0;
  function readTyping() {
    const found = new Map();
    const pane = qk('chatPane');
    // While searching, the pane shows results.
    const rows = pane && !searching ? qak('chatRow', pane) : [];
    for (const r of rows) {
      const line = qk('rowSecondary', r);
      if (!line || qk('rowLastMessage', line)) continue;
      const t = parseTyping(textOf(line.firstElementChild || line));
      const key = t && (rowKey(r) || rowTitle(r));
      if (key) found.set(key, t);
    }
    const header = qk('conversationHeader');
    const sub = header && qk('headerSubtitle', header);
    const t = sub && parseTyping(textOf(sub));
    if (t) {
      const key = currentKey(rows) || currentTitle(rows);
      if (key) found.set(key, t);
    }
    return Array.from(found, ([key, v]) => ({ key: key, kind: v.kind, who: v.who }));
  }
  function publishTyping() {
    try {
      const chats = active ? readTyping() : [];
      const json = JSON.stringify(chats);
      if (json === lastTyping && (!chats.length || Date.now() - lastTypingPost < TYPING_REPEAT_MS)) return;
      lastTyping = json;
      lastTypingPost = Date.now();
      post({ type: 'typing', chats: chats });
    } catch (e) {}
  }
  function watchTyping(on) {
    if (typingTimer) { clearInterval(typingTimer); typingTimer = null; }
    if (on) typingTimer = setInterval(publishTyping, TYPING_POLL_MS);
    publishTyping();
  }

  // WhatsApp Web's own logout, so the phone drops this device: menu, "Log out", then the dialog's
  // confirm button. Returns 'ok' once the confirm is clicked (or no dialog came); Swift then waits for
  // the QR screen and falls back to deleting the local data.
  const LOGOUT_WORDS = ['çıkış yap', 'log out']; // l10n:dom
  const isLogout = (el) => LOGOUT_WORDS.includes(norm(el.getAttribute('aria-label') || el.textContent));
  async function logOut() {
    if (!qk('sidePanel')) return 'not-logged-in';
    let item = qak('menuItem').find(isLogout);
    if (!item) {
      const menu = qk('menuButton');
      if (!menu) return 'no-menu';
      fire(menu);
      item = await waitFor(() => qak('menuItem').find(isLogout), 3000);
    }
    if (!item) {
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', keyCode: 27, bubbles: true }));
      return 'no-item';
    }
    fire(item);
    const confirm = await waitFor(() => {
      for (const d of qak('dialog')) {
        // The menu's own "Log out" item could sit in a matching container; it isn't the confirm button.
        const b = qak('dialogButton', d).filter((el) => isLogout(el) && !within(el, 'menuItem')).pop();
        if (b) return b;
      }
      return null;
    }, 4000);
    if (!confirm) return 'no-confirm';
    fire(confirm);
    return 'ok';
  }

  // Every chat archived (or none yet): no row has a name, and the left panel holds at most one row,
  // the "Archived" button. A broken row selector instead finds many nameless rows, or the list's grid
  // still counts rows (aria-rowcount), so it isn't taken for an empty list. If the list's own box
  // isn't found, the rows are counted in the whole left panel: a broken chatPane selector with working
  // rows still reports "chat list not found". Whether WhatsApp Web keeps #pane-side with every chat
  // archived isn't measured, so a missing box alone doesn't count as broken.
  function listEmpty(rows) {
    const side = qk('sidePanel');
    if (!side || qk('startupProgress')) return false;
    if (rows.some((r) => !!rowTitle(r))) return false;
    if (qak('chatRow', side).length > 1) return false;
    const pane = qk('chatPane');
    const grid = pane && qk('listGrid', pane);
    const count = grid ? parseInt(grid.getAttribute('aria-rowcount') || '0', 10) : 0;
    return !(count > 1);
  }

  // Closes the open chat the way WhatsApp Web's own Escape key does. Returns true once #main is gone.
  async function closeChat() {
    if (!qk('mainPanel')) return true;
    const esc = { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true };
    const press = (el) => {
      el.dispatchEvent(new KeyboardEvent('keydown', esc));
      el.dispatchEvent(new KeyboardEvent('keyup', esc));
    };
    press(composer() || qk('mainPanel'));
    let gone = await waitFor(() => !qk('mainPanel'), 800);
    if (!gone) {
      press(document.body);
      gone = await waitFor(() => !qk('mainPanel'), 1500);
    }
    lastState = '';
    publish();
    return !!gone;
  }

  // Not sent while searching: the list shows results then.
  function healthReport() {
    const loggedIn = !!qk('sidePanel');
    const main = qk('mainPanel');
    const rows = chatRows();
    const chatOpen = !!main || rows.some(rowSelected);
    return {
      type: 'health', loggedIn: loggedIn, chatOpen: chatOpen,
      chat: currentKey(rows) || currentTitle(rows),
      chatList: rows.some((r) => !!rowTitle(r)),
      listEmpty: listEmpty(rows),
      messageList: !!main && qak('messageRow', main).length > 0,
      composer: !!composer()
    };
  }
  setInterval(() => {
    if (searching) return;
    try { post(healthReport()); } catch (e) {}
  }, 3000);

  window.__bellcote = {
    insert: (title, text, mentions, key) => insertText(title, text, mentions, key),

    mentionCandidates: (title, query) => mentionCandidates(title, query),

    submit: (title, key) => submitText(title, key).finally(() => setSendBusy(false)),

    setActive: (on) => setActive(on),

    setQuiet: (on) => { quiet = !!on; return quiet; },

    refreshMessages: () => { lastMsgs = ''; publishMessages(); },

    openTitle: (title) => openByTitle(title),

    openKey: (key, title) => openByKey(key, title),

    closeChat: () => closeChat(),

    setCompact: (on) => { compact = !!on; applyLayout(); publish(); return compact; },

    refresh: () => { lastState = ''; publish(); },

    matches: (title) => matchInfo(title).ok,

    withRowBack: (id, fn) => withRowBack(id, fn),

    health: () => healthReport(),

    selectors: () => SEL,

    focusComposer: () => { const b = composer(); if (b) b.focus(); return !!b; },

    search: (query) => search(query),

    openSearchResult: (title) => openSearchResult(title),

    clearSearch: () => clearSearch(),

    loadOlder: () => loadOlder(),

    readMore: (id, all) => readMore(id, all),

    logOut: () => logOut()
  };
})();
"""#
}
