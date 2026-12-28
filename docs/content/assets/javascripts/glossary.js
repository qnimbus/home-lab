// Links the first use of each glossary term on a page to its entry.
//
// The abbr extension marks every use of a term, and of its plural, with an
// <abbr> carrying its definition as tooltip (docs/includes/abbreviations.md,
// generated from the Glossary page). The first one per page becomes a link,
// styled `.glossary-term`; the rest keep only the tooltip. A term and its
// plural share their tooltip, so they count as one. A term in a link or a
// heading is never linked and loses its <abbr>, so it has no underline or popup
// there. The anchor is the slug of the form on the page
// (#crds, #upses); on the Glossary page a plural's missing anchor falls back to
// the singular's (#crd, #ups), which docs/scripts/glossary.py checks is the term's slug.
document$.subscribe(() => {
  const glossary = "/reference/glossary/";

  const unmarked = ":is(a:not(.glossary-term), h1, h2, h3, h4, h5, h6) abbr";
  for (const abbr of document.querySelectorAll(`.md-content article ${unmarked}`)) {
    abbr.replaceWith(...abbr.childNodes);
  }

  if (location.pathname.endsWith(glossary)) {
    const id = decodeURIComponent(location.hash.slice(1));
    if (id && !document.getElementById(id) && id.endsWith("s")) {
      const singular = id.endsWith("es") && document.getElementById(id.slice(0, -2));
      const entry = singular || document.getElementById(id.slice(0, -1));
      // Moving the address there, rather than scrolling, gives the entry the
      // theme's offset for the sticky header
      if (entry) location.replace(`#${entry.id}`);
    }
    return;
  }

  const slug = (term) => term.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
  const seen = new Set();

  for (const abbr of document.querySelectorAll(".md-content article abbr")) {
    if (seen.has(abbr.title) || abbr.closest("a")) continue;
    seen.add(abbr.title);

    const link = document.createElement("a");
    link.className = "glossary-term";
    link.href = `${glossary}#${slug(abbr.textContent)}`;
    abbr.replaceWith(link);
    link.append(abbr);
  }
});
