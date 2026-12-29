// Runs in a Web Worker, after highlight.js. The page ends the worker if one block takes too long.
onmessage = ({ data: { id, text, language } }) => {
  let result = null;
  try {
    if (hljs.getLanguage(language)) result = hljs.highlight(text, { language, ignoreIllegals: true }).value;
  } catch { /* The block stays plain. */ }
  postMessage({ id, result });
};
