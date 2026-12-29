// Runs in a Web Worker, after mermaid.js. The page ends the worker if one diagram takes too long.
mermaid.initialize({
  startOnLoad: false,
  securityLevel: "strict",
  theme: "base",
  // The colors come from the Markus theme, so that every diagram is legible in light and dark.
  // Charts are the exception: their colors are fixed, so these show on both.
  themeVariables: { plotColorArray: ["#3f93b5", "#c97b45", "#4f9f69", "#c65f5f", "#8a78c2", "#8c8c8c"] },
  secure: ["theme", "themeVariables", "darkMode", "fontFamily"],
});
onmessage = async ({ data: { id, text, font, width: space } }) => {
  let result = null;
  try {
    const { svg, width } = await mermaid.render("diagram", text, {
      config: { fontFamily: font, gantt: { useWidth: space } },
    });
    result = { svg, width };
  } catch { /* The page shows the source. */ }
  postMessage({ id, result });
};
