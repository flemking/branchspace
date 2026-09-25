#!/usr/bin/env python3
"""Tells search engines which pages changed in a deploy, through IndexNow (Bing, Yandex, Seznam, Naver and others
share submissions; Bing's index also feeds ChatGPT search and Copilot).

    script/indexnow.py <built site dir>        run by script/deploy_site.sh right after a successful deploy

Only pages whose visible text changed since the last accepted submission are sent: rebuilds rename script bundles,
so the fingerprint ignores scripts, styles and markup. The key is the public file <key>.txt at the site root, which
proves the submissions come from the site's owner. This never fails a deploy; problems are printed as warnings and
the same pages are retried on the next deploy.
"""
import hashlib
import json
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

ENDPOINT = "https://api.indexnow.org/indexnow"
STATE = pathlib.Path.home() / ".cache" / "branchspace" / "indexnow.json"


def fingerprint(html: str) -> str:
    text = re.sub(r"<(script|style|noscript)\b.*?</\1>", " ", html, flags=re.S | re.I)
    text = re.sub(r"<[^>]+>", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return hashlib.sha256(text.encode()).hexdigest()


def main() -> int:
    out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "out")
    keys = [p.stem for p in out.glob("*.txt") if re.fullmatch(r"[0-9a-f]{32}", p.stem)]
    if len(keys) != 1:
        print(f"IndexNow: warning: expected one <key>.txt at the site root, found {len(keys)}; skipped")
        return 0
    key = keys[0]

    namespace = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
    urls = [loc.text.strip() for loc in ET.parse(out / "sitemap.xml").getroot().findall("s:url/s:loc", namespace)]
    host = urllib.parse.urlparse(urls[0]).netloc

    current = {}
    for url in urls:
        page = out / urllib.parse.urlparse(url).path.lstrip("/") / "index.html"
        if page.is_file():
            current[url] = fingerprint(page.read_text(encoding="utf-8", errors="replace"))

    try:
        previous = json.loads(STATE.read_text())
    except (OSError, ValueError):
        previous = {}
    changed = [url for url, value in current.items() if previous.get(url) != value]
    if not changed:
        print("IndexNow: no page text changed; nothing to submit")
        return 0

    body = json.dumps({"host": host, "key": key, "keyLocation": f"https://{host}/{key}.txt", "urlList": changed}).encode()
    request = urllib.request.Request(ENDPOINT, data=body, headers={"Content-Type": "application/json; charset=utf-8"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            status = response.status
    except urllib.error.HTTPError as error:
        status = error.code
    except (urllib.error.URLError, TimeoutError) as error:
        print(f"IndexNow: warning: couldn't reach {ENDPOINT} ({error}); will retry on the next deploy")
        return 0

    # 200 = accepted; 202 = accepted while the key file is being checked (first submissions).
    if status in (200, 202):
        STATE.parent.mkdir(parents=True, exist_ok=True)
        STATE.write_text(json.dumps(current, indent=1, sort_keys=True))
        print(f"IndexNow: submitted {len(changed)} changed page(s) (HTTP {status})")
        for url in changed:
            print(f"  {url}")
    else:
        reasons = {400: "bad request", 403: "key not valid", 422: "URLs don't match the host or key", 429: "too many requests"}
        print(f"IndexNow: warning: HTTP {status} ({reasons.get(status, 'unexpected')}); will retry on the next deploy")
    return 0


if __name__ == "__main__":
    sys.exit(main())
