import Foundation
import JavaScriptCore
import Testing
@testable import Bellcote

/// The media script runs in a DOM-less JavaScriptCore context; its top level only touches `window`.
struct MediaBridgeContractTests {
    private func loadedContext() throws -> JSContext {
        let ctx = try #require(JSContext())
        ctx.evaluateScript("var window = globalThis;")
        ctx.evaluateScript(BridgeMedia.script)
        #expect(ctx.exception == nil, "BridgeMedia.script çalışırken hata: \(String(describing: ctx.exception))")
        return ctx
    }

    private func exportedNames(_ ctx: JSContext) throws -> Set<String> {
        let keys = try #require(ctx.evaluateScript("Object.keys(window.__wbMedia || {})")?.toArray() as? [String])
        return Set(keys)
    }

    private func namesCalledFromSwift() throws -> Set<String> {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Bellcote", isDirectory: true)
        let walker = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pattern = try NSRegularExpression(pattern: #"window\.__wbMedia\.([A-Za-z_][A-Za-z0-9_]*)\s*\("#)
        var names = Set<String>()
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            for match in pattern.matches(in: text, range: range) {
                if let r = Range(match.range(at: 1), in: text) { names.insert(String(text[r])) }
            }
        }
        return names
    }

    /// A renamed or unexported function fails silently on the page with "undefined is not a function".
    @Test func everyFunctionSwiftCallsIsExported() throws {
        let ctx = try loadedContext()
        let exported = try exportedNames(ctx)
        let called = try namesCalledFromSwift()
        // Do not pass vacuously when no sources are found.
        #expect(called.isSuperset(of: ["begin", "append", "send", "fetchMedia", "readHeld", "releaseHeld"]))
        #expect(called.isSubset(of: exported), "Dışa açık olmayanlar: \(called.subtracting(exported).sorted())")
    }

    /// WhatsApp Web doesn't render album frames past the 4th in the chat, so the viewer opens on the last grid frame (3)
    /// and steps on with "next". A non-album message (-1) has no step.
    @Test func albumRouteOpensLastGridCellAndSteps() throws {
        let ctx = try loadedContext()
        func route(_ cell: Int) -> [Int] {
            let v = ctx.evaluateScript("JSON.stringify(window.__wbMedia.albumRoute(\(cell)))")?.toString() ?? ""
            guard let data = v.data(using: .utf8),
                  let d = try? JSONSerialization.jsonObject(with: data) as? [String: Int] else { return [] }
            return [d["open"] ?? -99, d["steps"] ?? -99]
        }
        #expect(route(2) == [2, 0])
        #expect(route(3) == [3, 0])
        #expect(route(4) == [3, 1])
        #expect(route(9) == [3, 6])
        #expect(route(-1) == [-1, 0])
    }

    /// Live (2026-12): three photos sent at once arrive as a "media-album" with three grid cells inside a
    /// msg-container. Reading it as a single photo showed only the first one.
    @Test func mediaAlbumInsideMessageContainerIsAnAlbum() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript(#"""
        var document = { body: null };
        function El(attrs, children) {
          this.attrs = attrs || {}; this.children = children || []; this.parentElement = null; this.tagName = 'DIV';
          this.children.forEach((c) => { c.parentElement = this; });
        }
        El.prototype.getAttribute = function (k) { return k in this.attrs ? this.attrs[k] : null; };
        El.prototype.matches = function (sel) {
          return sel.split(',').some((part) => {
            const m = part.trim().match(/^\[([\w-]+)(?:="([^"]*)")?\]$/);
            return !!m && (m[2] === undefined ? m[1] in this.attrs : this.attrs[m[1]] === m[2]);
          });
        };
        El.prototype.querySelectorAll = function (sel) {
          const out = [];
          const walk = (e) => e.children.forEach((c) => { if (c.matches(sel)) out.push(c); walk(c); });
          walk(this);
          return out;
        };
        El.prototype.querySelector = function (sel) { return this.querySelectorAll(sel)[0] || null; };
        El.prototype.closest = function (sel) {
          for (let e = this; e; e = e.parentElement) if (e.matches(sel)) return e;
          return null;
        };
        const cell = () => new El({ 'data-testid': 'media-album-grid-cell' }, [new El({ 'data-testid': 'image-thumb' })]);
        var box = new El({ 'data-testid': 'msg-container' }, [new El({ 'data-testid': 'media-album' }, [cell(), cell(), cell()])]);
        new El({ role: 'row' }, [new El({ 'data-id': '3AEE98B41A8A0AB330C4' }, [box])]);
        """#)
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        let json = ctx.evaluateScript("JSON.stringify(window.__wbMedia.describe(box, false))")?.toString() ?? ""
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        let d = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(d["albumCount"] as? Int == 3)
        #expect((d["albumThumbs"] as? [String])?.count == 3)
    }

    /// An album frame can be a video, so the MIME type, not the kind, sets the file extension.
    @Test func cacheFileExtensionFollowsMime() {
        let name = WebController.cacheFileName(kind: .photo, mime: "video/mp4", date: Date())
        #expect(name.hasSuffix(".mp4"))
    }

    @Test func scriptIsIdempotent() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("window.__first = window.__wbMedia;")
        ctx.evaluateScript(BridgeMedia.script)
        #expect(ctx.exception == nil)
        #expect(ctx.evaluateScript("window.__first === window.__wbMedia")?.toBool() == true)
    }

    @Test func readingAnUnknownHeldFileGivesNull() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            var out = 'bekliyor';
            window.__wbMedia.readHeld('yok', 0, 1024).then(function (v) { out = v; });
            """)
        // Promise microtasks run as evaluateScript returns.
        #expect(ctx.evaluateScript("out === null")?.toBool() == true)
        #expect(ctx.evaluateScript("window.__wbMedia.releaseHeld('yok')")?.toBool() == true)
    }

    /// A document sent from this Mac has no download button and no titled name in its bubble, only the name text,
    /// so the element showing the name (or the document icon) is clicked.
    @Test func ownSentDocumentWithoutDownloadButtonIsClickedByName() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            var clicks = [];
            function El(tag, text, attrs) {
              this.tag = tag; this.textContent = text || ''; this.children = []; this.attrs = attrs || {};
              this.parent = null;
            }
            El.prototype.closest = function (sel) {
              if (sel === '[role="row"]') return this.row || null;
              if (sel.indexOf('role="button"') >= 0 && this.button) return this.button;
              return null;
            };
            El.prototype.getAttribute = function (k) { return this.attrs[k] || null; };
            El.prototype.dispatchEvent = function (e) { clicks.push(this.tag + ':' + e.type); return true; };
            var row = new El('row'), msg = new El('msg'), name = new El('span', 'rapor.pdf'),
                button = new El('btn'), icon = new El('icon');
            msg.row = row; name.button = button; icon.button = button;
            row.contains = function (x) { return x === button; };
            var hasIcon = false, hasName = true;
            row.querySelectorAll = function (sel) {
              if (sel === 'span, div') return hasName ? [name] : [];
              if (sel.indexOf('data-icon*="PDF"') >= 0) return hasIcon ? [icon] : [];
              return [];
            };
            var document = { querySelector: function () { return msg; } };
            var CSS = { escape: function (s) { return s; } };
            function MouseEvent(type) { this.type = type; }
            """)
        #expect(ctx.exception == nil)
        #expect(ctx.evaluateScript("window.__wbMedia.clickDocument('m1', 'rapor.pdf')")?.toString() == "ok name")
        #expect(ctx.evaluateScript("clicks.join(',')")?.toString() == "btn:mousedown,btn:mouseup,btn:click")
        ctx.evaluateScript("clicks = []; hasName = false; hasIcon = true;")
        #expect(ctx.evaluateScript("window.__wbMedia.clickDocument('m1', 'rapor.pdf')")?.toString() == "ok icon")
        ctx.evaluateScript("hasIcon = false;")
        #expect(ctx.evaluateScript("window.__wbMedia.clickDocument('m1', 'rapor.pdf')")?.toString() == "no-button")
    }

    /// PDF ve resim belgelerinde WhatsApp tıklayınca indirmez, kendi görüntüleyicisini açar. Eskiden
    /// indirme hiç başlamıyor, kart 60 sn dönüp "Dosya indirilemedi" diyordu. Artık görüntüleyicideki
    /// İndir düğmesine basılır ve görüntüleyici kapatılır.
    @Test func documentOpenedInWhatsAppsViewerIsDownloadedFromThere() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            var clicks = [];
            var viewerShown = false;
            function El(tag, text) { this.tag = tag; this.textContent = text || ''; this.children = []; }
            El.prototype.closest = function (sel) {
              if (sel === '[role="row"]') return this.row || null;
              if (sel.indexOf('#main') >= 0) return this.inChat ? this : null;
              if (sel.indexOf('button') >= 0) return this.button || this;
              return null;
            };
            El.prototype.getAttribute = function () { return null; };
            El.prototype.getBoundingClientRect = function () { return { width: 20, height: 20 }; };
            El.prototype.dispatchEvent = function (e) {
              clicks.push(this.tag + ':' + e.type);
              if (this.tag === 'name' && e.type === 'click') viewerShown = true;
              if (this.tag === 'close' && e.type === 'click') viewerShown = false;
              return true;
            };
            var row = new El('row'), msg = new El('msg'), name = new El('name', 'rapor.pdf'),
                download = new El('download'), close = new El('close');
            msg.row = row; name.inChat = true;
            row.contains = function () { return false; };
            row.querySelectorAll = function (sel) { return sel === 'span, div' ? [name] : []; };
            var document = {
              querySelector: function () { return msg; },
              querySelectorAll: function (sel) {
                if (!viewerShown) return [];
                if (sel.indexOf('İndir') >= 0) return [download];
                if (sel.indexOf('Kapat') >= 0) return [close];
                return [];
              },
              dispatchEvent: function () { return true; },
              addEventListener: function () {}, removeEventListener: function () {}
            };
            var CSS = { escape: function (s) { return s; } };
            function MouseEvent(type) { this.type = type; }
            var setTimeout = function (f) { f(); };
            var out = 'bekliyor';
            window.__wbMedia.download('m1', 'rapor.pdf').then(function (v) { out = v; }, function (e) { out = 'hata ' + e; });
            """)
        #expect(ctx.exception == nil)
        #expect(ctx.evaluateScript("out")?.toString() == "ok name viewer")
        let clicks = ctx.evaluateScript("clicks.join(',')")?.toString() ?? ""
        #expect(clicks.contains("download:click"))
        #expect(clicks.contains("close:click"))
        #expect(ctx.evaluateScript("viewerShown")?.toBool() == false)
    }

    /// Bu Mac'ten gönderilen resim belgesinde ilk tıklama hiçbir şey yapmıyor; WhatsApp indirmeyi
    /// ikinci tıklamada <a download> ile başlatıyor. Eskiden kart 60 sn dönüp düşüyordu. Artık
    /// indirme başlayana dek yeniden tıklanır ve başladığı anda durulur (çift kopya inmez).
    @Test func ownSentDocumentIsClickedAgainUntilTheDownloadStarts() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            var nameClicks = 0, listener = null;
            var anchor = { closest: function () { return anchor; }, hasAttribute: function (k) { return k === 'download'; }, href: 'blob:x' };
            function El(tag, text) { this.tag = tag; this.textContent = text || ''; this.children = []; }
            El.prototype.closest = function (sel) {
              if (sel === '[role="row"]') return this.row || null;
              if (sel.indexOf('#main') >= 0) return this.inChat ? this : null;
              return null;
            };
            El.prototype.getAttribute = function () { return null; };
            El.prototype.dispatchEvent = function (e) {
              if (this.tag === 'name' && e.type === 'click') {
                nameClicks++;
                if (nameClicks === 2 && listener) listener({ target: anchor });
              }
              return true;
            };
            var row = new El('row'), msg = new El('msg'), name = new El('name', 'resim.png');
            msg.row = row; name.inChat = true;
            row.contains = function () { return false; };
            row.querySelectorAll = function (sel) { return sel === 'span, div' ? [name] : []; };
            var document = {
              querySelector: function () { return msg; },
              querySelectorAll: function () { return []; },
              addEventListener: function (t, f) { listener = f; },
              removeEventListener: function () { listener = null; }
            };
            var CSS = { escape: function (s) { return s; } };
            function MouseEvent(type) { this.type = type; }
            var setTimeout = function (f) { f(); };
            var out = 'bekliyor';
            window.__wbMedia.download('m1', 'resim.png').then(function (v) { out = v; }, function (e) { out = 'hata ' + e; });
            """)
        #expect(ctx.exception == nil)
        #expect(ctx.evaluateScript("out")?.toString() == "ok name retry=2")
        #expect(ctx.evaluateScript("nameClicks")?.toInt32() == 2)
    }

    /// Live (2026-11): a PDF bubble has no <img>; its first-page preview is an inline background-image
    /// (data: blur, then blob:) on a div inside data-testid="document-thumb". The blob: image becomes the
    /// thumbnail. The small file-type icon is never used, and a document without a preview has none.
    /// The poster is a script-made Image that is never on the page, so the encode queue must judge the
    /// bubble element, not the Image, when it skips media from a chat that has been closed.
    @Test func pdfDocumentPreviewComesFromBackgroundImage() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            var posted = [], drawn = [];
            window.webkit = { messageHandlers: { bellcote: { postMessage: function (m) { posted.push(m); } } } };
            var setTimeout = function (f) { f(); };
            // Like the real thing, an Image made in script is never on the page; the bubble's elements are.
            function Image() { this.complete = true; this.naturalWidth = 328; this.naturalHeight = 480; this.isConnected = false; }
            Image.prototype.addEventListener = function () {};
            Object.defineProperty(Image.prototype, 'currentSrc', { get: function () { return this.src; } });
            function FileReader() {}
            FileReader.prototype.readAsDataURL = function () { this.result = 'data:image/jpeg;base64,AAAA'; this.onload(); };
            var document = { createElement: function () {
              return { getContext: function () { return { drawImage: function (img) { drawn.push(img.src); } }; },
                       toBlob: function (cb) { cb({}); } };
            } };
            function El(attrs, rect, bg) {
              this.attrs = attrs; this.rect = rect; this.style = { backgroundImage: bg || '' }; this.kids = [];
              this.isConnected = true;
            }
            El.prototype.getAttribute = function (k) { return this.attrs[k] || null; };
            El.prototype.getBoundingClientRect = function () { return this.rect; };
            El.prototype.closest = function () { return null; };
            El.prototype.matches = function () { return false; };
            El.prototype.querySelector = function (sel) { return this.querySelectorAll(sel)[0] || null; };
            El.prototype.all = function () { var out = []; this.kids.forEach(function (k) { out.push(k); out = out.concat(k.all()); }); return out; };
            El.prototype.querySelectorAll = function (sel) {
              var want = sel.split(', ');
              return this.all().filter(function (el) {
                return want.some(function (w) {
                  if (w === '[style*="background-image"]') return !!el.style.backgroundImage;
                  var m = /^\\[([a-z-]+)([*^]?)="([^"]+)"\\]$/.exec(w);
                  if (!m) return false;
                  var v = el.attrs[m[1]];
                  if (!v) return false;
                  return m[2] === '*' ? v.indexOf(m[3]) >= 0 : m[2] === '^' ? v.indexOf(m[3]) === 0 : v === m[3];
                });
              });
            };
            function bubble(withPreview) {
              var box = new El({}, { width: 340, height: 200 });
              var doc = new El({ 'data-testid': 'document-thumb', title: 'istanbul21.pdf' }, { width: 330, height: 160 });
              var icon = new El({ 'data-testid': 'document-PDF-icon', 'data-icon': 'document-PDF-icon' }, { width: 26, height: 30 },
                                'url("data:image/png;base64,ICON")');
              box.kids.push(doc);
              if (withPreview) {
                var frame = new El({}, { width: 330, height: 100 });
                frame.kids.push(new El({}, { width: 330, height: 100 }, 'url("data:image/jpeg;base64,BLUR")'));
                frame.kids.push(new El({}, { width: 330, height: 100 }, 'url("blob:https://web.whatsapp.com/page1")'));
                doc.kids.push(frame);
              }
              doc.kids.push(icon);
              box.innerText = 'istanbul21.pdf\\n1 sayfa • PDF • 245 kB';
              return box;
            }
            var pdf = bubble(true), plain = bubble(false);
            var first = window.__wbMedia.describe(pdf, false);
            """)
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        #expect(ctx.evaluateScript("first.mediaKind")?.toString() == "document")
        #expect(ctx.evaluateScript("first.fileName")?.toString() == "istanbul21.pdf")
        // The encode queue has run (setTimeout and the stubs are synchronous); the second read has the key.
        #expect(ctx.evaluateScript("drawn.join(',')")?.toString() == "blob:https://web.whatsapp.com/page1")
        #expect(ctx.evaluateScript("posted.length === 1 && posted[0].type === 'thumb'")?.toBool() == true)
        let key = ctx.evaluateScript("window.__wbMedia.describe(pdf, false).thumb")?.toString() ?? ""
        #expect(!key.isEmpty)
        #expect(ctx.evaluateScript("posted[0].key")?.toString() == key)
        #expect(ctx.evaluateScript("window.__wbMedia.describe(plain, false).thumb")?.toString() == "")
        #expect(ctx.evaluateScript("drawn.length")?.toInt32() == 1)
    }

    /// A page with one voice message: pressing Play calls play() on an <audio> that isn't on the page.
    private func voicePage(_ ctx: JSContext) {
        ctx.evaluateScript("""
            var played = 0, events = [], presses = 0;
            var setTimeout = function (f) { f(); };
            function HTMLMediaElement() {}
            HTMLMediaElement.prototype.play = function () { played++; return Promise.resolve(); };
            var realPlay = HTMLMediaElement.prototype.play;
            var audio = new HTMLMediaElement();
            audio.tagName = 'AUDIO'; audio.src = 'blob:voice';
            audio.dispatchEvent = function (e) { events.push(e.type); return true; };
            var chime = new HTMLMediaElement();
            chime.tagName = 'AUDIO'; chime.src = 'https://static.whatsapp.net/chime.mp3';
            function Event(type) { this.type = type; }
            function MouseEvent(type) { this.type = type; }
            var CSS = { escape: function (s) { return s; } };
            var button = { closest: function () { return null; }, dispatchEvent: function (e) {
              if (e.type === 'click') { presses++; chime.play(); audio.play(); }
              return true;
            } };
            var row = { querySelectorAll: function (sel) { return sel.indexOf('audio_body') >= 0 ? [button] : []; },
                        querySelector: function () { return button; } };
            var msg = { closest: function () { return row; } };
            var document = { querySelector: function (sel) { return sel.indexOf('gone') >= 0 ? null : msg; } };
            var fetched = [];
            function fetch(url) { fetched.push(url); return Promise.resolve({ blob: function () {
              return Promise.resolve({ size: 2718, type: 'audio/ogg' }); } }); }
            var out = 'waiting';
            function run(p) { out = 'waiting'; p.then(function (v) { out = v; }, function (e) { out = 'error ' + e; }); }
            """)
    }

    @Test func aVoiceMessageIsReadWithoutPlayingOnThePage() throws {
        let ctx = try loadedContext()
        voicePage(ctx)
        ctx.evaluateScript("run(window.__wbMedia.fetchMedia('m1', 'audio', ''))")
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        #expect(ctx.evaluateScript("out.ok + ' ' + out.size + ' ' + out.type")?.toString() == "blob 2718 audio/ogg")
        #expect(ctx.evaluateScript("fetched.join()")?.toString() == "blob:voice")
        // Only WhatsApp's own chime really played, nothing told the sender "played", and play() is back.
        #expect(ctx.evaluateScript("played")?.toInt32() == 1)
        #expect(ctx.evaluateScript("events.length")?.toInt32() == 0)
        #expect(ctx.evaluateScript("HTMLMediaElement.prototype.play === realPlay")?.toBool() == true)
        ctx.evaluateScript("run(window.__wbMedia.voicePlayed('m1'))")
        #expect(ctx.evaluateScript("out")?.toString() == "ok")
        #expect(ctx.evaluateScript("events.join()")?.toString() == "playing")
        ctx.evaluateScript("run(window.__wbMedia.fetchMedia('gone', 'audio', ''))")
        #expect(ctx.evaluateScript("out")?.toString() == "no-message")
    }

    /// WhatsApp withdraws the blob: URL when the row leaves the viewport; the second try gets a new one.
    @Test func aVoiceMessageWhoseAddressWasWithdrawnIsReadAgain() throws {
        let ctx = try loadedContext()
        voicePage(ctx)
        ctx.evaluateScript("""
            var good = fetch, tries = 0;
            fetch = function (url) { tries++; return tries === 1 ? Promise.reject(new Error('gone')) : good(url); };
            run(window.__wbMedia.fetchMedia('m1', 'audio', ''));
            """)
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        #expect(ctx.evaluateScript("out.ok + ' ' + tries + ' ' + presses")?.toString() == "blob 2 2")
        // Not for ever.
        ctx.evaluateScript("tries = 0; fetch = function () { tries++; return Promise.reject(new Error('gone')); };")
        ctx.evaluateScript("run(window.__wbMedia.fetchMedia('m1', 'audio', ''))")
        #expect(ctx.evaluateScript("out + ' ' + tries")?.toString() == "fetch-failed 2")
    }

    /// A message whose file never arrives must not keep the next one waiting.
    @Test func anAbandonedVoiceMessageStopsWaiting() throws {
        let ctx = try loadedContext()
        voicePage(ctx)
        ctx.evaluateScript("""
            audio.src = '';
            var ticks = 0;
            setTimeout = function (f) { ticks++; if (ticks === 3) window.__wbMedia.abandonVoice(); f(); };
            run(window.__wbMedia.fetchMedia('m1', 'audio', ''));
            """)
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        #expect(ctx.evaluateScript("out")?.toString() == "abandoned")
        #expect((ctx.evaluateScript("ticks")?.toInt32() ?? 99) < 6)
    }

    @Test func theVoiceLengthComesFromTheSeekBar() throws {
        let ctx = try loadedContext()
        ctx.evaluateScript("""
            function length(text, max) {
              var bar = { closest: function () { return null; },
                          getAttribute: function (k) { return k === 'aria-valuetext' ? text : k === 'aria-valuemax' ? max : null; } };
              var body = { closest: function () { return null; } };
              var box = { matches: function () { return false; }, querySelector: function () { return null; },
                          querySelectorAll: function (sel) {
                            return sel === '[role="slider"]' ? [bar] : sel.indexOf('ptt_audio_body') >= 0 ? [body] : []; } };
              var d = window.__wbMedia.describe(box, false);
              return d.mediaKind + ' ' + d.duration;
            }
            """)
        #expect(ctx.evaluateScript("length('0:00/0:07', '7')")?.toString() == "audio 7")
        #expect(ctx.evaluateScript("length('0:03/12:30', '750')")?.toString() == "audio 750")
        #expect(ctx.evaluateScript("length('0:00/1:02:03', null)")?.toString() == "audio 3723")
        #expect(ctx.evaluateScript("length(null, '9')")?.toString() == "audio 9")
        #expect(ctx.evaluateScript("length(null, null)")?.toString() == "audio 0")
    }

    /// `mediaKind()` in `Bridge.script` returns exactly the `MediaPlaceholder` raw values, so a
    /// token renamed on one side fails here instead of falling back to "Message" at run time.
    @Test func mediaKindTokensMatchMediaPlaceholder() throws {
        let script = Bridge.script
        let start = try #require(script.range(of: "function mediaKind(box) {"))
        let end = try #require(script.range(of: "\n  }", range: start.upperBound..<script.endIndex))
        let body = String(script[start.upperBound..<end.lowerBound])
        let pattern = try NSRegularExpression(pattern: #"return '([a-z]+)';"#)
        let range = NSRange(body.startIndex..., in: body)
        let returned = Set(pattern.matches(in: body, range: range).compactMap { match in
            Range(match.range(at: 1), in: body).map { String(body[$0]) }
        })
        #expect(returned == Set(MediaPlaceholder.allCases.map(\.rawValue)))
    }
}
