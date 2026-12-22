// Links the first use of each glossary term on a page to its entry.
//
// The abbr extension marks every use of a term with an <abbr> carrying its
// definition as tooltip (docs/includes/abbreviations.md, generated from the
// Glossary page). The first one per page becomes a link, styled
// `.glossary-term`; the rest keep only the tooltip. Headings, existing links
// and the Glossary page itself are left alone. The anchor is the term's slug,
// which docs/scripts/glossary.py checks against the page.
document$.subscribe(() => {
  const glossary = "/reference/glossary/";
  if (location.pathname.endsWith(glossary)) return;

  const slug = (term) => term.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
  const seen = new Set();

  for (const abbr of document.querySelectorAll(".md-content article abbr")) {
    const term = abbr.textContent;
    if (seen.has(term) || abbr.closest("a, h1, h2, h3, h4, h5, h6")) continue;
    seen.add(term);

    const link = document.createElement("a");
    link.className = "glossary-term";
    link.href = `${glossary}#${slug(term)}`;
    abbr.replaceWith(link);
    link.append(abbr);
  }
});
