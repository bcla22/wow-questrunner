// Draws the ```mermaid blocks GitHub draws itself. Mermaid is only fetched on a page that has one,
// pinned to one version and checked against its hash.
(function () {
    "use strict";
    var blocks = document.querySelectorAll("code.language-mermaid");
    if (!blocks.length) return;

    var script = document.createElement("script");
    script.src = "https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js";
    script.integrity = "sha384-z0cuOi4jvuyyFKlaE/uufTDT1IuX+FasUgwIYWcQpTQbzihEruzZs4waB7YMxREO";
    script.crossOrigin = "anonymous";
    script.onload = function () {
        var nodes = Array.prototype.map.call(blocks, function (code) {
            var node = document.createElement("div");
            node.className = "mermaid";
            node.textContent = code.textContent;
            code.parentNode.replaceWith(node);
            return node;
        });
        // Its own colours in both themes: the diagram sits on a dark panel (wow.css).
        window.mermaid.initialize({
            startOnLoad: false,
            theme: "base",
            themeVariables: {
                darkMode: true,
                background: "#12151d",
                primaryColor: "#1c2130",
                primaryBorderColor: "#b8924a",
                primaryTextColor: "#eadfc4",
                lineColor: "#c9a45c",
                fontFamily: '"Open Sans", sans-serif'
            }
        });
        // Boxes are sized from their text, so measure it in the loaded font.
        document.fonts.load('16px "Open Sans"').then(function () {
            window.mermaid.run({ nodes: nodes });
        });
    };
    document.head.appendChild(script);
})();
