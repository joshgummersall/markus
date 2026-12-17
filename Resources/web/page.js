// Runs in an isolated content world. Scripts inside documents never run.
// Native calls `markus.*`; the page reports back through `post`.
const markus = (() => {
  "use strict";

  const post = (type, body = {}) =>
    window.webkit.messageHandlers.markus.postMessage({ type, ...body });

  // ---- Sanitizing ----

  // Removed with their contents. Any other tag that is not allowed is replaced by its contents.
  const DROPPED = new Set(
    ("script style iframe frame frameset object embed applet template noscript textarea select " +
      "button svg math link meta base title audio video canvas dialog").split(" "));
  const ALLOWED = new Set(
    ("a abbr b bdi bdo blockquote br caption center cite code col colgroup dd del details dfn div dl " +
      "dt em figcaption figure h1 h2 h3 h4 h5 h6 hr i img input ins kbd li mark ol p picture pre q " +
      "rp rt ruby s samp section small source span strike strong sub summary sup table tbody td " +
      "tfoot th thead tr tt u ul var wbr").split(" "));
  const ATTRIBUTES = new Set(
    ("href src srcset media alt title width height align valign colspan rowspan open checked start " +
      "reversed value id name lang dir class datetime aria-label aria-hidden").split(" "));

  function resolve(value, base) {
    try { return new URL(value, base); } catch { return null; }
  }

  // Local images go through the app's own scheme, because a page may not read file: URLs.
  function imageURL(value, options) {
    const url = resolve(value, options.base);
    if (!url) return null;
    if (url.protocol === "file:") return "markus-file://local" + url.pathname;
    if (url.protocol === "data:") return url.href;
    if (url.protocol === "https:" || url.protocol === "http:") {
      return options.remoteImages ? url.href : null;
    }
    return null;
  }

  function imageSet(value, options) {
    return value.trim().split(/,\s+/).map((candidate) => {
      const [source, ...size] = candidate.trim().split(/\s+/);
      const url = imageURL(source, options);
      return url && [url, ...size].join(" ");
    }).filter(Boolean).join(", ");
  }

  function cleanAttributes(element, options) {
    for (const { name, value } of [...element.attributes]) {
      if (!ATTRIBUTES.has(name)) {
        element.removeAttribute(name);
      } else if (name === "href") {
        const url = value.startsWith("#") ? value : resolve(value, options.base)?.href;
        if (url && /^(#|https?:|mailto:|file:)/i.test(url)) element.setAttribute("href", url);
        else element.removeAttribute("href");
      } else if (name === "src" || name === "srcset") {
        const url = name === "src" ? imageURL(value, options) : imageSet(value, options);
        if (url) element.setAttribute(name, url);
        else element.removeAttribute(name);
      }
    }
  }

  function sanitize(root, options) {
    for (const element of [...root.querySelectorAll("*")]) {
      const tag = element.localName;
      const isCheckbox = tag === "input" && element.getAttribute("type") === "checkbox";
      if (DROPPED.has(tag) || (tag === "input" && !isCheckbox)) {
        element.remove();
      } else if (!ALLOWED.has(tag) || element.namespaceURI !== "http://www.w3.org/1999/xhtml") {
        element.replaceWith(...element.childNodes);
      } else {
        cleanAttributes(element, options);
        if (isCheckbox) {
          element.type = "checkbox";
          element.disabled = true;
        }
      }
    }
  }

  // ---- Headings ----

  // Matches the anchors that GitHub generates.
  function addAnchors(root) {
    const used = new Map();
    for (const heading of root.querySelectorAll("h1, h2, h3, h4, h5, h6")) {
      const slug = heading.textContent.trim().toLowerCase()
        .replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "").replace(/ /g, "-");
      let count = used.get(slug) ?? 0;
      let id = count ? `${slug}-${count}` : slug;
      while (used.has(id)) id = `${slug}-${++count}`;
      used.set(slug, count + 1);
      if (id !== slug) used.set(id, 1);
      heading.dataset.anchor = id;
    }
  }

  const headings = () => [...document.querySelectorAll("[data-anchor]")].map((heading) => ({
    level: Number(heading.localName[1]), title: heading.textContent.trim(), anchor: heading.dataset.anchor,
  }));

  function findAnchor(anchor) {
    const name = CSS.escape(anchor);
    return document.querySelector(`[data-anchor="${name}"], [id="${name}"], a[name="${name}"]`)
      ?? document.querySelector(`[data-anchor="${CSS.escape(anchor.toLowerCase())}"]`);
  }

  // ---- Code blocks ----

  // Highlights a block only when it is near the screen, which keeps long documents fast.
  const highlighter = new IntersectionObserver((entries) => {
    for (const { isIntersecting, target } of entries) {
      if (!isIntersecting) continue;
      highlighter.unobserve(target);
      const language = /(?:^|\s)language-([^\s]+)/.exec(target.className)?.[1];
      if (!language || !hljs.getLanguage(language) || target.textContent.length > 200_000) continue;
      target.innerHTML = hljs.highlight(target.textContent, { language, ignoreIllegals: true }).value;
    }
  }, { rootMargin: "1000px" });

  function decorate(block) {
    const blocks = block.matches("pre") ? [block] : block.querySelectorAll("pre");
    for (const pre of blocks) {
      const code = pre.querySelector(":scope > code");
      if (!code) continue;
      const frame = document.createElement("div");
      frame.className = "markus-code";
      const button = document.createElement("button");
      button.className = "markus-copy";
      button.textContent = "Copy";
      pre.replaceWith(frame);
      frame.append(pre, button);
      highlighter.observe(code);
    }
  }

  // ---- Rendering ----

  let scrollTimer = 0;
  let shown = []; // One { key, node } for each top-level block on the page.
  let target = null; // A position to hold while images load, until the user scrolls.

  function parse(html, options) {
    const body = new DOMParser().parseFromString(html, "text/html").body;
    sanitize(body, options);
    addAnchors(body);
    const nodes = [...body.childNodes];
    // Detach every node at once. Taking blocks out one by one is quadratic in WebKit, because
    // each removal searches past the blank text nodes left behind.
    body.replaceChildren();
    return nodes
      .filter((node) => node.nodeType === 1 || (node.nodeType === 3 && node.data.trim()))
      .map((node) => {
        if (node.nodeType === 1) return { key: node.outerHTML, node };
        const span = document.createElement("span");
        span.textContent = node.data;
        return { key: span.outerHTML, node: span };
      });
  }

  // Replaces only the blocks that changed, so the rest keep their images, highlighting and place.
  function update(next) {
    const article = document.querySelector("article");
    let start = 0;
    while (start < shown.length && start < next.length && shown[start].key === next[start].key) start++;
    let end = 0;
    while (end < shown.length - start && end < next.length - start &&
      shown[shown.length - 1 - end].key === next[next.length - 1 - end].key) end++;

    const old = shown.slice(start, shown.length - end);
    const positions = new Map(); // Where each key occurs in `old`, in order.
    old.forEach(({ key }, index) => {
      if (positions.has(key)) positions.get(key).push(index);
      else positions.set(key, [index]);
    });

    const middle = [];
    const fragment = document.createDocumentFragment();
    let position = 0; // Everything in `old` before this is reused or removed.
    for (const block of next.slice(start, next.length - end)) {
      const index = positions.get(block.key)?.find((candidate) => candidate >= position);
      if (index === undefined) {
        fragment.append(block.node);
        decorate(block.node);
        middle.push({ key: block.key, node: fragment.lastChild });
      } else {
        for (const { node } of old.slice(position, index)) node.remove();
        old[index].node.before(fragment);
        middle.push(old[index]);
        position = index + 1;
      }
    }
    for (const { node } of old.slice(position)) node.remove();
    article.insertBefore(fragment, end ? shown[shown.length - end].node : null);
    shown = [...shown.slice(0, start), ...middle, ...shown.slice(shown.length - end)];
  }

  // `isNew` means a different document, so nothing on the page is worth keeping.
  function render(html, options) {
    const next = parse(html, options);
    if (options.isNew) {
      document.querySelector("article").replaceChildren();
      shown = [];
      target = null;
      clearTimeout(scrollTimer);
      scrollTimer = 0;
      window.scrollTo(0, 0);
    }
    const y = window.scrollY;
    const visible = shown.filter(({ node }) => node.getBoundingClientRect().bottom > 0).slice(0, 50)
      .map(({ node }) => ({ node, top: node.getBoundingClientRect().top }));
    update(next);
    const anchor = y > 0 && visible.find(({ node }) => node.isConnected);
    window.scrollTo(0, anchor ? window.scrollY + anchor.node.getBoundingClientRect().top - anchor.top : y);
    return headings();
  }

  function scrollToAnchor(anchor) {
    const element = anchor === "" || anchor === "top" ? document.body : findAnchor(anchor);
    if (!element) return false;
    target = null;
    for (let parent = element.parentElement; parent; parent = parent.parentElement) {
      if (parent.localName === "details") parent.open = true;
    }
    element.scrollIntoView();
    return true;
  }

  function scrollTo(y) {
    target = y;
    window.scrollTo(0, y);
  }

  // ---- Events ----

  const linkAt = (event) => event.target.closest?.("a[href]")?.getAttribute("href");

  function follow(event) {
    const href = linkAt(event);
    if (!href) return;
    event.preventDefault();
    if (!href.startsWith("#")) {
      post("link", { href, background: event.metaKey || event.button === 1 });
      return;
    }
    let anchor = href.slice(1);
    try { anchor = decodeURIComponent(anchor); } catch { /* Use it as written. */ }
    post("anchor", { anchor });
  }

  document.addEventListener("click", (event) => {
    const button = event.target.closest?.(".markus-copy");
    if (!button) return follow(event);
    post("copy", { text: button.parentElement.querySelector("code").textContent });
    button.textContent = "Copied";
    setTimeout(() => { button.textContent = "Copy"; }, 1200);
  });
  document.addEventListener("auxclick", (event) => { if (event.button === 1) follow(event); });

  let hovered = "";
  document.addEventListener("mouseover", (event) => {
    const href = linkAt(event) ?? "";
    if (href !== hovered) post("hover", { href: hovered = href });
  });
  document.documentElement.addEventListener("mouseleave", () => post("hover", { href: hovered = "" }));

  document.addEventListener("scroll", () => {
    scrollTimer ||= setTimeout(() => {
      scrollTimer = 0;
      post("scroll", { y: window.scrollY });
    }, 200);
  }, { passive: true });

  document.addEventListener("load", () => { if (target !== null) window.scrollTo(0, target); }, true);
  for (const type of ["wheel", "keydown", "mousedown"]) {
    document.addEventListener(type, () => { target = null; }, { passive: true });
  }

  return {
    render, scrollToAnchor, scrollTo,
    setTheme: (css) => { document.getElementById("theme").textContent = css; },
    painted: () => new Promise((done) => {
      requestAnimationFrame(() => requestAnimationFrame(done));
      setTimeout(done, 500); // A hidden page draws no frames.
    }),
  };
})();
