// Runs in an isolated content world. Scripts inside documents never run.
// Native calls `markus.*`; the page reports back through `post`.
const markus = (() => {
  "use strict";

  const post = (type, body = {}) =>
    window.webkit.messageHandlers.markus.postMessage({ type, ...body });

  // The app shows some text from the document in its own labels. macOS takes a time that grows with
  // the square of the length to lay out some scripts, so that text must be short.
  const LABEL_LIMIT = 300;
  const ADDRESS_LIMIT = 2_000;

  // Reads only as much text as it needs, because nested elements can repeat a long text many times.
  function shortText(element) {
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    let text = "";
    while (text.length < LABEL_LIMIT && walker.nextNode()) {
      text = (text + walker.currentNode.data).trimStart().slice(0, LABEL_LIMIT);
    }
    return text.trim();
  }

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
      "reversed value id name lang dir class datetime aria-label aria-hidden data-sourcepos").split(" "));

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

  // Each candidate is an address and at most one size, such as "2x" or "300w". Anything else is
  // dropped, because WebKit might read it as another address.
  function imageSet(value, options) {
    return value.trim().split(/,\s+|(?<=\s[\d.]{1,9}[wx]),/).map((candidate) => {
      const [source, size, ...rest] = candidate.trim().split(/\s+/);
      if (rest.length || (size && !/^[\d.]+[wx]$/.test(size))) return null;
      const url = imageURL(source, options);
      return url && (size ? `${url} ${size}` : url);
    }).filter(Boolean).join(", ");
  }

  function cleanAttributes(element, options) {
    for (const { name, value } of [...element.attributes]) {
      if (!ATTRIBUTES.has(name) || (name === "name" && element.localName !== "a")) {
        element.removeAttribute(name);
      } else if (name === "class") {
        // The app's own parts use these names.
        element.className = value.split(/\s+/).filter((part) => !part.startsWith("markus-")).join(" ");
      } else if (name === "title") {
        element.title = value.slice(0, LABEL_LIMIT);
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
      const slug = shortText(heading).toLowerCase()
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
    level: Number(heading.localName[1]), title: shortText(heading), anchor: heading.dataset.anchor,
  }));

  function findAnchor(anchor) {
    const name = CSS.escape(anchor);
    return document.querySelector(`[data-anchor="${name}"], [id="${name}"], a[name="${name}"]`)
      ?? document.querySelector(`[data-anchor="${CSS.escape(anchor.toLowerCase())}"]`);
  }

  // ---- Code blocks ----

  // highlight.js runs in a worker, so a slow block cannot freeze the page. Some crafted blocks take
  // it a time that grows with the square of their length, so a block that takes longer than this
  // stays plain, and a new worker takes the rest.
  const HIGHLIGHT_TIME = 3_000; // Milliseconds
  const workerURL = URL.createObjectURL(new Blob([HIGHLIGHT_WORKER], { type: "text/javascript" }));
  let worker = null;
  let waiting = []; // Code elements, in the order they came near the screen.
  let job = null; // { id, code, text, timer }
  let jobCount = 0;
  let whenHighlighted = () => {}; // Called when no block is waiting.

  function startWorker() {
    const started = new Worker(workerURL);
    started.onmessage = ({ data: { id, html } }) => {
      if (id !== job?.id) return;
      const { code, text, timer } = job;
      clearTimeout(timer);
      job = null;
      if (html !== null && code.isConnected && code.textContent === text) {
        code.innerHTML = html;
        refreshFind();
      }
      highlightNext();
    };
    return started;
  }

  function stopHighlighting() {
    if (!job) return;
    clearTimeout(job.timer);
    worker.terminate();
    worker = job = null;
  }

  function highlightNext() {
    if (job) return;
    let code;
    do code = waiting.shift(); while (code && !code.isConnected);
    if (!code) return whenHighlighted();
    worker ??= startWorker();
    const id = ++jobCount;
    const timer = setTimeout(() => {
      stopHighlighting();
      highlightNext();
    }, HIGHLIGHT_TIME);
    job = { id, code, text: code.textContent, timer };
    worker.postMessage({ id, text: job.text, language: code.dataset.language });
  }

  // Highlights a block only when it is near the screen, which keeps long documents fast.
  const highlighter = new IntersectionObserver((entries) => {
    for (const { isIntersecting, target } of entries) {
      if (isIntersecting) queue(target);
    }
    highlightNext();
  }, { rootMargin: "1000px" });

  function queue(code) {
    highlighter.unobserve(code);
    const language = /(?:^|\s)language-([^\s]+)/.exec(code.className)?.[1];
    if (!language || code.dataset.language) return;
    code.dataset.language = language;
    waiting.push(code);
  }

  // Highlights every block, for printing. Blocks that are not done in time print plain.
  const HIGHLIGHT_ALL_TIME = 5_000; // Milliseconds
  function highlightAll() {
    document.querySelectorAll(".markus-code > pre > code").forEach(queue);
    return new Promise((done) => {
      whenHighlighted = done;
      setTimeout(done, HIGHLIGHT_ALL_TIME);
      highlightNext();
    });
  }

  function decorate(block) {
    const blocks = block.matches("pre") ? [block] : block.querySelectorAll("pre");
    for (const pre of blocks) {
      const code = pre.querySelector(":scope > code");
      if (!code) continue;
      if (code.children.length) {
        // Plain text has no hidden parts, so Copy copies exactly what is on screen.
        for (const line of code.querySelectorAll("br")) line.replaceWith("\n");
        code.textContent = code.textContent;
      }
      highlighter.observe(code);
      const frame = document.createElement("div");
      frame.className = "markus-code";
      const button = document.createElement("button");
      button.className = "markus-copy";
      button.textContent = "Copy";
      pre.replaceWith(frame);
      frame.append(pre, button);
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
        // Lines move when text above a block changes, and that is not a change to the block.
        if (node.nodeType === 1) return { key: node.outerHTML.replace(SOURCEPOS, ""), node };
        const span = document.createElement("span");
        span.textContent = node.data;
        return { key: span.outerHTML, node: span };
      });
  }

  const SOURCEPOS = / data-sourcepos="[^"]*"/g;

  // Gives a block that stays the lines of its new copy, which has the same shape.
  function moveLines(kept, fresh) {
    if (kept.nodeType !== 1 || kept.dataset.sourcepos === fresh.dataset.sourcepos) return;
    const now = fresh.querySelectorAll("[data-sourcepos]");
    kept.querySelectorAll("[data-sourcepos]").forEach((element, index) => {
      element.dataset.sourcepos = now[index].dataset.sourcepos;
    });
    if (fresh.dataset.sourcepos) kept.dataset.sourcepos = fresh.dataset.sourcepos;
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
        moveLines(old[index].node, block.node);
        middle.push(old[index]);
        position = index + 1;
      }
    }
    for (const { node } of old.slice(position)) node.remove();
    for (let i = 0; i < start; i++) moveLines(shown[i].node, next[i].node);
    for (let i = 1; i <= end; i++) moveLines(shown[shown.length - i].node, next[next.length - i].node);
    article.insertBefore(fragment, end ? shown[shown.length - end].node : null);
    shown = [...shown.slice(0, start), ...middle, ...shown.slice(shown.length - end)];
  }

  // `isNew` means a different document, so nothing on the page is worth keeping.
  function render(html, options) {
    hideHints();
    if (options.isNew) {
      waiting = [];
      stopHighlighting();
      document.querySelector("article").replaceChildren();
      shown = [];
      clearFind();
      target = goal = null;
      clearTimeout(scrollTimer);
      scrollTimer = 0;
      window.scrollTo(0, 0);
    }
    // After the old document is gone, so that a failure cannot leave it under the new title.
    const next = parse(html, options);
    const y = window.scrollY;
    const visible = shown.filter(({ node }) => node.getBoundingClientRect().bottom > 0).slice(0, 50)
      .map(({ node }) => ({ node, top: node.getBoundingClientRect().top }));
    update(next);
    refreshFind();
    const anchor = y > 0 && visible.find(({ node }) => node.isConnected);
    window.scrollTo(window.scrollX, anchor ? window.scrollY + anchor.node.getBoundingClientRect().top - anchor.top : y);
    noteTopBlock();
    reportedSection = undefined;
    watchSection();
    return headings();
  }

  // The box of the block that holds line `number` of a Markdown file: the last block that starts on
  // or before it. Null when the file has no such block.
  function blockBox(number) {
    const elements = document.querySelectorAll("[data-sourcepos]");
    let found = elements[0];
    for (const element of elements) {
      if (Number.parseInt(element.dataset.sourcepos, 10) > number) break;
      found = element;
    }
    if (!found) return null;
    const rect = found.getBoundingClientRect();
    return { top: rect.top + window.scrollY, height: rect.height };
  }

  // A band behind the line that was asked for. It stays until Escape.
  function markLine({ top, height }) {
    clearLine();
    const pre = document.querySelector("article");
    const mark = document.createElement("div");
    mark.className = "markus-line";
    mark.style.top = `${top - (pre.getBoundingClientRect().top + window.scrollY)}px`;
    mark.style.height = `${height}px`;
    pre.append(mark);
    requestAnimationFrame(() => requestAnimationFrame(() => mark.classList.add("on")));
  }

  function clearLine() {
    for (const mark of document.querySelectorAll(".markus-line")) {
      mark.classList.remove("on");
      setTimeout(() => mark.remove(), 400);
    }
  }

  // Returns "missing", "stayed" or "moved".
  function scrollToAnchor(anchor) {
    landed = null;
    const line = /^L([1-9]\d*)$/.exec(anchor);
    const box = line && blockBox(Number(line[1]));
    if (box) {
      markLine(box);
      return leap(() => window.scrollTo(window.scrollX, Math.max(0, box.top - window.innerHeight / 4))) ? "moved" : "stayed";
    }
    const element = anchor === "" || anchor === "top" ? document.body : findAnchor(anchor);
    if (!element) return "missing";
    for (let parent = element.parentElement; parent; parent = parent.parentElement) {
      if (parent.localName === "details") parent.open = true;
    }
    const moved = leap(() => element.scrollIntoView());
    if (element.dataset.anchor !== undefined) landed = { heading: element, y: window.scrollY };
    watchSection(); // The page may be there already, and then no scroll event comes.
    return moved ? "moved" : "stayed";
  }

  function scrollTo(y) {
    goal = null;
    target = y;
    window.scrollTo(window.scrollX, y);
  }

  // ---- Width changes ----

  let topBlock = null; // The block at the top of the screen, and its position.

  function noteTopBlock() {
    const article = document.querySelector("article");
    let node = document.elementFromPoint(window.innerWidth / 2, 8);
    while (node && node.parentElement !== article) node = node.parentElement;
    topBlock = node && window.scrollY > 0 ? { node, top: node.getBoundingClientRect().top } : null;
  }

  // Text wraps differently at a new width, so this keeps the same block at the top.
  function keepTopBlock() {
    if (!topBlock?.node.isConnected || target !== null || goal !== null) return;
    window.scrollTo(window.scrollX, window.scrollY + topBlock.node.getBoundingClientRect().top - topBlock.top);
  }

  // The app paints this color behind the page, where it shows while the page changes size.
  function reportBackground() {
    post("background", { color: getComputedStyle(document.documentElement).backgroundColor });
  }

  function setTheme(css) {
    const style = document.getElementById("theme");
    if (style.textContent === css) return;
    style.textContent = css;
    reportBackground();
  }

  // ---- Keyboard movement ----

  // Keys move the page along a critically damped spring: it speeds up from rest, slows into place
  // without overshooting, and a repeated key moves the goal without losing speed.
  const SPRING = 24; // Per second. A move takes about 7 / SPRING seconds.
  let goal = null; // Where a glide is heading.
  let glideY = 0; // The exact position. WebKit rounds the real one.
  let velocity = 0; // Pixels per second
  let lastFrame = 0;
  // A key held in one direction goes faster after a second, up to this many times as far a step.
  const HOLD_DELAY = 1_000; // Milliseconds
  const HOLD_RAMP = 1_000; // Milliseconds to reach full speed
  const HOLD_SPEED = 2.5;
  let heldSince = 0;
  let smooth = true; // From the smooth setting.

  function glide(distance) {
    const now = performance.now();
    if (goal === null || Math.sign(goal - glideY) !== Math.sign(distance)) heldSince = now;
    const held = Math.min(1, Math.max(0, (now - heldSince - HOLD_DELAY) / HOLD_RAMP));
    return glideTo((goal ?? window.scrollY) + distance * (1 + (HOLD_SPEED - 1) * held));
  }

  // Layout rounding can leave the real edge a pixel short of the computed one, so a glide
  // that aims at an edge counts as arrived when it is this close.
  const EDGE_SLACK = 2;
  const reach = (y, limit) => (y <= 0 || y >= limit ? EDGE_SLACK : 0.5);

  // The window height counts a horizontal scrollbar, which the page cannot scroll under.
  const maxScroll = () => document.documentElement.scrollHeight - document.documentElement.clientHeight;

  // Returns whether the page will move.
  function glideTo(y) {
    target = null;
    const limit = maxScroll();
    const isMoving = goal !== null;
    if (!isMoving) {
      glideY = window.scrollY;
      velocity = 0;
    }
    goal = Math.max(0, Math.min(limit, y));
    // Already at the edge: a held key must not restart the spring on every repeat.
    if (!isMoving && Math.abs(goal - window.scrollY) < Math.max(1, reach(goal, limit))) {
      goal = null;
      return false;
    }
    const moves = isMoving || goal !== window.scrollY;
    if (!smooth || matchMedia("(prefers-reduced-motion: reduce)").matches) {
      window.scrollTo(window.scrollX, goal);
      goal = null;
    } else if (!isMoving) {
      lastFrame = performance.now();
      requestAnimationFrame(glideStep);
    }
    return moves;
  }

  function glideStep(now) {
    if (goal === null) return;
    let time = Math.max(0, Math.min(now - lastFrame, 100)) / 1000;
    lastFrame = now;
    const limit = maxScroll();
    // Small steps keep the spring steady when a frame comes late.
    while (time > 0) {
      const step = Math.min(time, 0.004);
      velocity += (SPRING * SPRING * (goal - glideY) - 2 * SPRING * velocity) * step;
      glideY += velocity * step;
      // Speed built up by a held key must not carry past an edge and spring back.
      if (glideY <= 0 || glideY >= limit) {
        glideY = Math.max(0, Math.min(limit, glideY));
        velocity = 0;
      }
      time -= step;
    }
    if (Math.abs(goal - glideY) < reach(goal, limit) && Math.abs(velocity) < 20) {
      window.scrollTo(window.scrollX, goal);
      goal = null;
      return;
    }
    window.scrollTo(window.scrollX, glideY);
    requestAnimationFrame(glideStep);
  }

  // Ends a glide at its goal. Tests need it, since a hidden page draws no frames.
  function finishGlide() {
    if (goal !== null) window.scrollTo(window.scrollX, goal);
    goal = null;
  }

  const scrollLines = (count) => glide(count * 60);
  const scrollHalfPages = (count) => glide(count * window.innerHeight / 2);

  // Returns whether the page moved.
  function leap(move) {
    const start = window.scrollY;
    goal = target = null;
    move();
    return window.scrollY !== start;
  }

  function scrollToEdge(isBottom) {
    landed = null;
    watchSection();
    return glideTo(isBottom ? Infinity : 0);
  }

  function scrollToHeading(count) {
    const all = [...document.querySelectorAll("[data-anchor]")].filter((h) => h.getClientRects().length);
    // A heading that was just jumped to sits 16px from the top (scroll-margin-top in base.css).
    const candidates = count > 0
      ? all.filter((h) => h.getBoundingClientRect().top > 18)
      : all.filter((h) => h.getBoundingClientRect().top < 14).reverse();
    const heading = candidates[Math.min(Math.abs(count), candidates.length) - 1];
    return heading !== undefined && leap(() => heading.scrollIntoView());
  }

  // ---- Current section ----

  // The heading that the last jump went to, and where the page stopped. It stays current until the page moves, because
  // a heading near the end cannot reach the top of the window, and a short section leaves the next one in the top third.
  let landed = null;

  // The last heading in the top third of the window or above it, whatever its level, or the last one at the bottom of the page.
  // So a section counts once about two thirds of the window shows it, not only when its heading reaches the top.
  function currentHeading() {
    if (landed?.heading.isConnected && Math.abs(window.scrollY - landed.y) < 2) return landed.heading.dataset.anchor;
    landed = null;
    const atBottom = maxScroll() > 0 && window.scrollY >= maxScroll() - 4; // Zoom and fractions can leave it a pixel short.
    let found = null;
    let first = null;
    for (const heading of document.querySelectorAll("[data-anchor]")) {
      if (!heading.getClientRects().length) continue;
      first ??= heading;
      if (!atBottom && heading.getBoundingClientRect().top > window.innerHeight / 3) break;
      found = heading;
    }
    // Above the first heading, which includes the top and a bounce past it, the first heading stays marked.
    return (found ?? first)?.dataset.anchor ?? null;
  }

  let reportedSection; // Undefined until the app has heard of this document.
  let sectionFrame = 0;
  function reportSection() {
    sectionFrame = 0;
    const anchor = currentHeading();
    if (anchor === reportedSection) return;
    reportedSection = anchor;
    post("section", { anchor });
  }
  const watchSection = () => { sectionFrame ||= requestAnimationFrame(reportSection); };

  // ---- Find ----

  const BLOCKS = "p, li, h1, h2, h3, h4, h5, h6, pre, td, th, dt, dd, summary, blockquote, div, article";
  let search = null; // { text, ranges, index }

  // Smart case, as in Vim: a capital letter in the search makes it match case.
  function findRanges(text) {
    const matchesCase = text !== text.toLowerCase();
    const walker = document.createTreeWalker(document.querySelector("article"), NodeFilter.SHOW_TEXT,
      (node) => node.parentElement.closest(".markus-copy") ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT);
    const pieces = []; // Text nodes, and where each starts in `all`.
    let all = "";
    let block = null;
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const nextBlock = node.parentElement.closest(BLOCKS);
      if (nextBlock !== block) all += "\n"; // Keeps a match from running from one block into the next.
      block = nextBlock;
      pieces.push({ node, start: all.length });
      const folded = matchesCase ? node.data : node.data.toLowerCase();
      // A few letters change length in lower case, which would shift every later match.
      all += folded.length === node.length ? folded : node.data;
    }
    const ranges = [];
    let piece = 0;
    const locate = (offset) => {
      while (piece + 1 < pieces.length && pieces[piece + 1].start <= offset) piece++;
      return [pieces[piece].node, offset - pieces[piece].start];
    };
    for (let at = all.indexOf(text); at >= 0; at = all.indexOf(text, at + text.length)) {
      const range = document.createRange();
      range.setStart(...locate(at));
      const [node, offset] = locate(at + text.length - 1);
      range.setEnd(node, offset + 1);
      ranges.push(range);
    }
    return ranges;
  }

  function paintMatches() {
    CSS.highlights.set("markus-match", new Highlight(...search.ranges));
    const current = search.ranges[search.index];
    const highlight = current ? new Highlight(current) : new Highlight();
    highlight.priority = 1;
    CSS.highlights.set("markus-current", highlight);
  }

  // Finds `text` and moves by `step` matches. A step of 0 starts from the current match, or from
  // the top of the screen. Returns the number of the current match and the total.
  function find(text, step) {
    if (!text) {
      clearFind();
      return { number: 0, total: 0 };
    }
    const old = search?.ranges?.[search.index];
    const isSame = search?.text === text && old !== undefined;
    const ranges = isSame ? search.ranges : findRanges(text);
    let index = isSame ? search.index : -1;
    if (!isSame && ranges.length) {
      const isNext = old
        ? (range) => range.compareBoundaryPoints(Range.START_TO_START, old) >= 0
        : (range) => range.getBoundingClientRect().top >= 0;
      index = Math.max(0, ranges.findIndex(isNext));
      // The match that was just chosen is the first step forward.
      if (step > 0 && !old) step--;
    }
    if (ranges.length) index = (((index + step) % ranges.length) + ranges.length) % ranges.length;
    search = { text, ranges, index };
    paintMatches();
    if (ranges.length) reveal(ranges[index]);
    return { number: index + 1, total: ranges.length };
  }

  function reveal(range) {
    for (let parent = range.startContainer.parentElement; parent; parent = parent.parentElement) {
      if (parent.localName === "details") parent.open = true;
    }
    const { top, bottom, left, right } = range.getBoundingClientRect();
    // A wide table can put a match past the side of the window.
    const x = left < 0 || right > window.innerWidth ? left - window.innerWidth / 3 : 0;
    if (top >= 40 && bottom <= window.innerHeight - 40 && !x) return;
    goal = target = null;
    // scrollTo, not scrollBy: after a long scrollBy WebKit can leave the new place blank until the next scroll.
    const dy = top >= 40 && bottom <= window.innerHeight - 40 ? 0 : top - window.innerHeight / 3;
    window.scrollTo(window.scrollX + x, window.scrollY + dy);
  }

  // Call after the page's text nodes change.
  function refreshFind() {
    if (!search) return;
    search.ranges = findRanges(search.text);
    search.index = Math.min(search.index, search.ranges.length - 1);
    paintMatches();
  }

  function clearFind() {
    search = null;
    CSS.highlights.clear();
    repaint();
  }

  // WebKit can leave slivers of a cleared highlight on screen, so make it paint the article again.
  function repaint() {
    const article = document.querySelector("article");
    article.style.opacity = "0.999";
    requestAnimationFrame(() => { article.style.opacity = ""; });
  }

  // ---- Link hints ----

  const HINT_KEYS = "sadfjklewcmpgh";
  let hints = null; // { layer, background, hasShift, typed, links: Map(label -> link) }

  function hideHints() {
    hints?.layer.remove();
    hints = null;
  }

  function showHints(background) {
    hideHints();
    const places = [];
    for (const link of document.querySelectorAll("article a[href]")) {
      const box = [...link.getClientRects()].find((r) =>
        r.width && r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth);
      if (box) places.push({ link, box });
    }
    if (!places.length) return false;
    let length = 1;
    while (HINT_KEYS.length ** length < places.length) length++;
    const layer = document.createElement("div");
    const links = new Map();
    places.forEach(({ link, box }, index) => {
      let label = "";
      for (let rest = index, i = 0; i < length; i++, rest = Math.floor(rest / HINT_KEYS.length)) {
        label += HINT_KEYS[rest % HINT_KEYS.length];
      }
      const tag = document.createElement("span");
      tag.className = "markus-hint";
      tag.textContent = label;
      tag.style.left = `${Math.max(0, box.left - 4)}px`;
      tag.style.top = `${Math.max(0, box.top - 8)}px`;
      layer.append(tag);
      links.set(label, link);
    });
    document.body.append(layer);
    hints = { layer, background, hasShift: false, typed: "", links };
    return true;
  }

  // After `f`, Shift on any letter opens the link in a new tab in front. Returns false if no hints are on screen, so the key keeps its usual meaning.
  function typeHint(key) {
    if (!hints) return false;
    const typed = hints.typed + key.toLowerCase();
    hints.hasShift ||= key !== key.toLowerCase();
    const { links, background, hasShift, layer } = hints;
    if (links.has(typed)) {
      hideHints();
      follow(links.get(typed).getAttribute("href"), background ? "backgroundTab" : hasShift ? "newTab" : "sameTab");
    } else if ([...links.keys()].some((label) => label.startsWith(typed))) {
      hints.typed = typed;
      for (const tag of layer.children) tag.hidden = !tag.textContent.startsWith(typed);
    } else {
      hideHints();
    }
    return true;
  }

  // ---- Events ----

  const linkAt = (event) => event.target.closest?.("a[href]")?.getAttribute("href");

  // `destination` is a case of `Destination` in Link.swift.
  function follow(href, destination) {
    if (!href.startsWith("#")) {
      post("link", { href, destination });
      return;
    }
    let anchor = href.slice(1);
    try { anchor = decodeURIComponent(anchor); } catch { /* Use it as written. */ }
    post("anchor", { anchor });
  }

  function followClick(event) {
    const href = linkAt(event);
    if (!href) return;
    event.preventDefault();
    follow(href, event.button === 1 ? "backgroundTab" : event.metaKey ? "newTab" : "sameTab");
  }

  document.addEventListener("click", (event) => {
    const button = event.target.closest?.(".markus-copy");
    if (!button) return followClick(event);
    post("copy", { text: button.parentElement.querySelector(":scope > pre > code").textContent });
    button.textContent = "Copied";
    setTimeout(() => { button.textContent = "Copy"; }, 1200);
  });
  document.addEventListener("auxclick", (event) => { if (event.button === 1) followClick(event); });

  let hovered = "";
  document.addEventListener("mouseover", (event) => {
    const href = linkAt(event) ?? "";
    if (href !== hovered) {
      hovered = href;
      post("hover", { href: href.slice(0, ADDRESS_LIMIT) });
    }
  });
  document.documentElement.addEventListener("mouseleave", () => post("hover", { href: hovered = "" }));

  document.addEventListener("scroll", () => {
    hideHints();
    watchSection();
    scrollTimer ||= setTimeout(() => {
      scrollTimer = 0;
      noteTopBlock();
      post("scroll", { y: window.scrollY });
    }, 200);
  }, { passive: true });

  document.addEventListener("load", () => { if (target !== null) window.scrollTo(window.scrollX, target); }, true);
  for (const type of ["wheel", "keydown", "mousedown"]) {
    document.addEventListener(type, () => { target = goal = null; }, { passive: true });
  }
  document.addEventListener("mousedown", () => { hideHints(); clearFind(); });
  window.addEventListener("resize", () => { hideHints(); keepTopBlock(); watchSection(); });
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", reportBackground);
  reportBackground();

  return {
    render, scrollToAnchor, scrollTo, scrollLines, scrollHalfPages, scrollToEdge, scrollToHeading, finishGlide,
    setSmooth: (value) => { smooth = value; },
    currentHeading, showHints, typeHint, hideHints, find, clearFind, clearLine,
    setTheme, highlightAll,
    painted: () => new Promise((done) => {
      requestAnimationFrame(() => requestAnimationFrame(done));
      setTimeout(done, 500); // A hidden page draws no frames.
    }),
  };
})();
