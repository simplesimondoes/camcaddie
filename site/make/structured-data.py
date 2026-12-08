#!/usr/bin/env python3
"""Rewrites the structured data in index.html from the page itself.

Search engines read the questions twice: once on the page and once here. Run this after
changing a question or an answer so the two cannot drift apart:

    python3 make/structured-data.py
"""
import html, json, pathlib, re

page = pathlib.Path(__file__).resolve().parent.parent / "index.html"
text = page.read_text()

def plain(fragment):
    return html.unescape(re.sub(r"<[^>]+>", "", fragment)).strip()

questions = [
    {"@type": "Question", "name": plain(q), "acceptedAnswer": {"@type": "Answer", "text": plain(a)}}
    for q, a in re.findall(r"<summary>(.*?)</summary>\s*<p>(.*?)</p>", text, re.S)
]
description = plain(re.search(r'<meta name="description" content="(.*?)">', text).group(1))

data = [
    {"@context": "https://schema.org", "@type": "WebSite", "name": "Sonna Tracer", "url": "https://sonnatracer.com/"},
    {
        "@context": "https://schema.org",
        "@type": "SoftwareApplication",
        "name": "Sonna Tracer",
        "description": description,
        "url": "https://sonnatracer.com/",
        "image": "https://sonnatracer.com/assets/og.jpg",
        "applicationCategory": "SportsApplication",
        "operatingSystem": "iOS 17 or later",
        "publisher": {"@type": "Organization", "name": "Sonna Golf", "url": "https://www.sonnagolf.com"},
    },
    {"@context": "https://schema.org", "@type": "FAQPage", "mainEntity": questions},
]
block = "".join(
    f'\n<script type="application/ld+json">{json.dumps(item, ensure_ascii=False)}</script>' for item in data
)
text, count = re.subn(r"<!-- ld:start -->.*?<!-- ld:end -->", lambda _: f"<!-- ld:start -->{block}\n<!-- ld:end -->", text, flags=re.S)
assert count == 1, "the ld:start / ld:end markers are missing from index.html"
page.write_text(text)
print(f"{len(questions)} questions written")
