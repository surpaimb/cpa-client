"""Static website contracts. Run with python3 -B site/test_pages.py."""
import re
import unittest
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlencode, urlsplit

from sync import sync_release as mirror

ROOT = Path(__file__).resolve().parent


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.links = []
        self.assets = []
        self.ids = []
        self.feed((ROOT / path).read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            self.ids.append(attrs["id"])
        if tag == "a":
            self.links.append(attrs["href"])
        if tag in ("img", "script"):
            self.assets.append(attrs["src"])
        if tag == "link" and attrs["rel"] in ("stylesheet", "icon"):
            self.assets.append(attrs["href"])


class SiteTest(unittest.TestCase):
    def test_partner_links(self):
        home = Page("downloads/index.html")
        partner = Page("partners/index.html")
        self.assertIn("/partners/#apply", home.links)
        self.assertIn("apply", partner.ids)
        self.assertIn("/guides/infistar/", partner.links)
        self.assertEqual(partner.links.count("#apply"), 2)
        self.assertFalse(any("issues/new" in link for link in partner.links))
        page = (ROOT / "partners/index.html").read_text()
        for marker in ('action="/partners/apply"', 'id="request"', 'id="number"', 'id="email"'):
            self.assertIn(marker, page)
        for marker in ("DEMO-001", "预览收件与回复", "GitHub 公开提交"):
            self.assertNotIn(marker, page)
        for href in partner.links:
            if href.startswith("/#"):
                self.assertIn(href[2:], home.ids)

    def test_configs_only_forward_the_preset(self):
        domains = ("cpa.aishui.ren", "ethergate.cn", "api.88api.net", "infistar.cc")
        links = [link for link in Page("downloads/index.html").links if link.startswith("cpaclient:")]
        self.assertEqual(links, ["cpaclient://setup?" + urlencode({"url": f"https://{d}/v1"})
                                 for d in domains])

    def test_local_assets(self):
        config = (ROOT / "nginx/partners.inc").read_text()
        allowed = "|".join(re.findall(r'location ~ "([^"]+)"', config))
        for file in ("downloads/index.html", "partners/index.html"):
            page = Page(file)
            self.assertEqual(len(page.ids), len(set(page.ids)))
            for link in page.assets:
                url = urlsplit(link)
                self.assertFalse(url.netloc)
                self.assertTrue((ROOT / url.path.lstrip("/")).is_file(), link)
                if url.path.startswith("/partners/"):
                    self.assertRegex(url.path, allowed)

    def test_ethergate_brand(self):
        asset = "/partners/icons/ethergate.svg"
        self.assertIn("方括号之门", (ROOT / asset[1:]).read_text())
        for path, count in (("downloads/index.html", 2), ("partners/index.html", 1)):
            images = [url for url in Page(path).assets if "ethergate" in url]
            self.assertEqual(images, [asset] * count)
        self.assertFalse((ROOT / asset[1:]).with_suffix(".png").exists())

    def test_next_release(self):
        template = (ROOT / "downloads/index.html").read_text(encoding="utf-8")
        version = "9.8.7"
        inventory = {n: {"size": 2345000} for n in
                     [*mirror.installer_names(version), *mirror.channel_names(version)]}
        normal = mirror.render(template, version, inventory)
        self.assertIn("<span>v9.8.7</span>", normal)
        self.assertNotIn("渠道版", normal)
        for channel in mirror.CHANNELS:
            page = mirror.channel_page(template, version, channel, inventory)
            self.assertEqual(page.count(f'class="download" href="/downloads/CPA-{version}-{channel}-'), 2)
            self.assertIn('href="/">下载不含统计的通用版', page)


if __name__ == "__main__":
    unittest.main()
