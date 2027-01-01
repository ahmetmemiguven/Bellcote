/// Sends WhatsApp's title, which carries the unread count, through the bridge instead of the page's real title.
///
/// WebKit keeps a page fully awake once it changes its title in the background, and then never frees its
/// memory (`WebController.trim`). So the real title stays as loaded. If WhatsApp ever changes the
/// `<title>` element itself, the web view's title still brings the count; only the trimming stops.
enum PageTitle {
    static let script = """
    (() => {
      const native = Object.getOwnPropertyDescriptor(Document.prototype, 'title');
      let title = null;
      Object.defineProperty(document, 'title', {
        configurable: true,
        get: () => title === null ? native.get.call(document) : title,
        set: (value) => {
          value = String(value);
          if (value === title) return;
          title = value;
          try { window.webkit.messageHandlers.bellcote.postMessage({ type: 'title', title: value }); } catch (e) {}
        }
      });
    })();
    """
}
