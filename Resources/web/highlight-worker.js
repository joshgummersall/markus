// Runs in a Web Worker, after highlight.js. The page ends the worker if one block takes too long.
onmessage = ({ data: { id, text, language } }) => {
  let html = null;
  try {
    if (hljs.getLanguage(language)) html = hljs.highlight(text, { language, ignoreIllegals: true }).value;
  } catch { /* The block stays plain. */ }
  postMessage({ id, html });
};
