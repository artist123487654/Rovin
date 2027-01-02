"""Generate just the public site from tracked assets, bilingual docs and a Releases snapshot."""
import json
import re
import shutil
import sys
from html import escape, unescape
from pathlib import Path
from urllib.parse import unquote
from xml.etree import ElementTree
from html.parser import HTMLParser

import mistune

SITE = Path(__file__).resolve().parent
REPO = SITE.parent
GH = 'https://github.com/artist123487654/Rovin'
BASE = '/Rovin/'
ORIGIN = 'https://artist123487654.github.io'
WEB = ORIGIN + BASE
OUT = Path(sys.argv[1]).resolve()
PREVIEWS = Path(sys.argv[3]) if len(sys.argv) > 3 else None
if OUT.exists() and any(OUT.iterdir()):
    sys.exit('Please build into an empty directory.')
OUT.mkdir(parents=True, exist_ok=True)


def release():
    releases = json.loads(Path(sys.argv[2]).read_text(encoding='utf8'))
    for item in sorted(releases, key=lambda x: x.get('published_at') or '', reverse=True):
        tag = item['tag_name']
        if item['draft'] or not item['published_at'] or not re.fullmatch(r'v\d+\.\d+\.\d+(-beta)?', tag):
            continue
        prefix = 'Rovin-' + tag[1:] + '-'
        files = [prefix + suffix for suffix in ('windows-x64-setup.exe', 'universal.apk', 'linux.tar.gz')]
        files.append('Installers-SHA256.txt')
        available = {a['name'] for a in item['assets'] if a['state'] == 'uploaded'}
        if set(files) <= available:
            return tag, [f'{GH}/releases/download/{tag}/{f}' for f in files]
    sys.exit('No complete release found.')


TAG, FILES = release()
PAGES = {
    'use-cases': ('使用案例', 'Use cases'),
    'install': ('安装与升级', 'Installation'),
    'guide': ('使用指南', 'User guide'),
    'faq': ('费用与常见问题', 'Costs & FAQ'),
    'privacy': ('数据与隐私', 'Privacy'),
    'architecture': ('架构与开发', 'Architecture'),
    'changelog': ('更新记录', 'Changelog'),
}
DESCRIPTIONS = {
    '': ('Rovin 是开源、自托管的 AI RSS 阅读器。按兴趣筛选新闻，让研究 Agent 查阅原文、整理简报。主机运行在 Windows 或 Linux 上，支持 Android 客户端。',
         'Rovin is an open-source, self-hosted AI RSS reader. Filter news by your interests, check original sources and schedule follow-ups on Windows or Linux. Read on Android.'),
    'use-cases': ('一款律师用的 IDE 给文档编辑器开发者带来灵感，一篇新闻引出一项测试建议。看看 Rovin 如何把订阅内容和手头的项目联系起来。',
                  'How an IDE for lawyers gave me ideas for a document editor, and how a news story inspired a test plan.'),
    'install': ('在 Windows 或 Linux 上部署 Rovin 主机，连接 Android 客户端，升级并备份你的数据。',
                'Install a Rovin host on Linux or Windows, connect Android, and back up and upgrade your RSS library.'),
    'guide': ('设置 RSS 订阅、初筛兴趣和模型，用对话和定时任务跟进研究。',
              'Configure RSS sources, language, AI filtering, your research agent and scheduled tasks.'),
    'faq': ('查看 Rovin 的 30 天模型费用样例、资源占用和常见问题。', 'Estimate model costs and resource usage, and troubleshoot collection and pairing.'),
    'privacy': ('了解哪些数据保留在主机上，哪些内容可能发给模型服务商。', 'See what Rovin stores on your host and what your model providers may receive.'),
    'architecture': ('了解主机、初筛与研究 Agent 的分工，以及如何构建客户端。', 'How the host, screening model, research agent and clients work together.'),
    'changelog': ('查看 Rovin 的新功能、修复和升级提示。', 'Read about new features, fixes and upgrade notes in each Rovin release.'),
}
ICONS = {
    'globe': '<circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18"/>',
    'arrow': '<path d="M4 12h16m-6-6 6 6-6 6"/>',
    'external': '<path d="M5 19 19 5M6 5h13v13"/>',
    'download': '<path d="M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5"/>',
    'paper': '<path d="M3 4h14v14a2 2 0 0 0 4 0V7h-4M3 4v14a2 2 0 0 0 2 2h14M7 8h6m-6 4h6m-6 4h3"/>',
    'chat': '<path d="M4 4h16v13H9l-5 4zM8 9h8m-8 4h5"/>',
    'stats': '<path d="M4 20V10m5 10V4m6 16v-7m5 7V7"/>',
    'github': '<path fill="currentColor" stroke="none" d="M12 .9a11.3 11.3 0 0 0-3.58 22c.57.1.77-.24.77-.54v-2.12c-3.14.68-3.8-1.33-3.8-1.33-.52-1.3-1.26-1.65-1.26-1.65-1.03-.7.08-.69.08-.69 1.14.08 1.74 1.17 1.74 1.17 1.01 1.73 2.65 1.23 3.3.94.1-.74.4-1.23.72-1.52-2.5-.28-5.14-1.26-5.14-5.58 0-1.24.44-2.24 1.16-3.04-.12-.29-.5-1.44.12-3 0 0 .95-.3 3.12 1.16a10.75 10.75 0 0 1 5.68 0c2.16-1.46 3.11-1.16 3.11-1.16.63 1.56.24 2.71.12 3a4.4 4.4 0 0 1 1.17 3.04c0 4.34-2.65 5.29-5.17 5.57.4.35.77 1.04.77 2.1v3.11c0 .3.2.65.78.54A11.3 11.3 0 0 0 12 .9Z"/>',
}


def icon(name):
    return f'<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">{ICONS[name]}</svg>'


def route(en, page=''):
    return BASE + ('en/' if en else '') + (page + '/' if page else '')


def render_docs(en, page):
    source = (REPO / 'docs' / (page + ('.en' if en else '') + '.md')).read_text(encoding='utf8')
    source = re.sub(r'^> \[(English|简体中文)\]\(.*?\)\s*', '', source, flags=re.M)
    source = re.sub(r'^# (.+?)\n\s*(?:---\s*)?', '', source, count=1)
    # Documentation is repository-controlled, including a few inline HTML links.
    md = mistune.create_markdown(escape=False, plugins=['table'])
    html = md(source)
    def link(m):
        name, lang = m.groups()
        if name == '../README':
            return 'href="' + route(bool(lang))
        if name not in PAGES:
            raise ValueError(name)
        return 'href="' + route(bool(lang), name)
    html = re.sub(r'href="(\.\./README|[\w-]+)(\.en)?\.md', link, html)
    html = html.replace('<table>', '<div class="table" tabindex="0"><table>').replace('</table>', '</table></div>')
    html = html.replace('<hr />', '<hr>').replace('<br />', '<br>').replace('style="text-align:right"', 'class="amount"')
    html = re.sub(r'(href="[^"]*#)(?=\d)', r'\1section-', html)
    if html.find('<h3>') >= 0 and html.find('<h3>') < html.find('<h2>'):
        html = html.replace('<h3>', '<h2>', 1).replace('</h3>', '</h2>', 1)
    def heading(m):
        level, title = m.groups()
        slug = re.sub(r'[^\w -]', '', unescape(re.sub('<[^>]+>', '', title)).lower()).replace(' ', '-')
        if slug[:1].isdigit():
            slug = 'section-' + slug
        return f'<h{level} id="{slug}">{title}</h{level}>'
    html = re.sub('<h([23])>(.+?)</h[23]>', heading, html)
    menu = []
    for key, labels in PAGES.items():
        current = ' aria-current="page"' if key == page else ''
        menu.append(f'<a href="{route(en, key)}"{current}>{escape(labels[en])}</a>')
    title = escape(PAGES[page][en])
    label = 'Documentation' if en else '文档'
    return f"""<div class="docs"><nav aria-label="{label}"><strong>{label}</strong>{''.join(menu)}</nav>
    <article><h1>{title}</h1>{html}</article></div>"""


def home(en):
    def t(zh, english):
        return english if en else zh
    home_url = route(en)
    suffix = '-en' if en else ''
    mobile = (f'<source type="image/webp" media="(max-width: 680px)" srcset="{BASE}images/rovin{suffix}.webp">' if PREVIEWS else '')
    labels = [t('今日报纸', 'Daily paper'), t('研究对话', 'Research chat'), t('运行统计', 'Activity')]
    previews = ''.join(
        f'<button class="view" type="button" aria-pressed="{str(i == 0).lower()}" data-image="{BASE}images/{name}{suffix}.png">{icon(key)}{labels[i]}</button>'
        for i, (key, name) in enumerate([('paper','rovin'), ('chat','desktop-chat'), ('stats','desktop-stats')]))
    platforms = [
        ('Windows', 'x64 · EXE', t('桌面端内置主机。Windows 安装包尚未签名。', 'Includes the desktop app and host. The Windows installer is unsigned.')),
        ('Android', 'APK', t('连接 Windows 或 Linux 主机，和电脑共用同一份报纸。', 'Connect to your Windows or Linux host to read the same edition on your phone.')),
        (t('Linux 主机','Linux host'), 'TAR.GZ', t('在家用服务器或云主机上运行后台服务，供电脑和手机连接。', 'Run the background service on a home server or VM for your desktop and phone.')),
    ]
    downloads = ''.join(f"""<div><h3>{platform}</h3><p>{copy}</p>
        <a class="textlink" aria-label="{t('下载','Download')} {kind} · {platform}" href="{FILES[i]}">{icon('download')}{t('下载','Download')} {kind}</a></div>"""
        for i,(platform,kind,copy) in enumerate(platforms))
    return f"""
    <section class="hero">
      <a class="edition" href="{GH}/releases/tag/{TAG}"><span></span> {TAG.replace('-beta',' Beta')} {icon('arrow')}</a>
      <h1>{t('一份每天<em>为你</em><span>重新编辑的报纸。</span>','A daily paper, edited <em>for you.</em>')}</h1>
      <p>{t('Rovin 是一款开源、自托管的 AI RSS 阅读器。写下你关心的问题，让它从订阅里挑出相关文章。研究 Agent 可以查阅原文、整理简报，过几天再查一次进展。','Rovin is a self-hosted AI RSS reader. Describe what you’re working on to filter your feeds. Ask the research agent to check sources, write a brief or revisit a story next week.')}</p>
      <div class="actions"><a class="button" href="#download">{icon('download')}{t('下载 Rovin','Download Rovin')}</a>
        <a class="button secondary" href="{GH}">{icon('github')}{t('查看源码','View on GitHub')}</a></div>
    </section>
    <section class="viewer" aria-label="{t('产品截图','Product screenshots')}">
      <div class="views" hidden>{previews}</div>
      <figure><a id="full" href="{BASE}images/rovin{suffix}.png">
        <picture>{mobile}<img id="shot" width="2402" height="1412" fetchpriority="high" src="{BASE}images/rovin{suffix}.png" alt="{t('Windows 和 Android 上的今日报纸','Daily paper on Windows and Android')}"></picture></a>
        <figcaption>{t('示例数据 · 点击图片查看原图','Sample data · Select the image to open it full size')}</figcaption>
      </figure>
    </section>
    <section class="spread" id="inside">
      <article>
        <p class="kicker">{t('编辑部手记','From the editor')}</p>
        <h2>{t('有些线索，搜之前想不到。','What would you never think to search for?')}</h2>
        <p>{t('开发文档编辑器时，我没想过去看律师用的 IDE。后来 Rovin 在订阅里发现了一款，还建议我研究它的几种实现方式。','While I was building a document editor, Rovin spotted an IDE for lawyers in my feeds and suggested technical ideas I could borrow. I’d never thought to look at legal software.')}</p>
        <a class="textlink" href="{home_url}use-cases/">{t('看看 Rovin 找到了什么','See what Rovin found')}{icon('arrow')}</a>
      </article>
      <div class="process">
        <h3>{t('写下你关心的问题','Describe your interests')}</h3>
        <p>{t('用几句话告诉初筛模型你想读什么。更具体的项目背景可以另写在「关于我」里，留给研究 Agent。','Set filtering preferences in plain language. Give your research agent richer project context in About Me.')}</p>
        <h3>{t('回到原文，核对证据','Check the evidence')}</h3>
        <p>{t('初筛模型选出候选报道，研究 Agent 可以查阅原文，对照历史笔记，列出与你的判断相反的证据。','A screening model shortlists articles. The agent can read the originals, compare them with past notes and flag counterevidence.')}</p>
        <h3>{t('约个时间再查进展','Keep a question open')}</h3>
        <p>{t('在对话里让 Agent 寻找新信源、复查漏选条目，或约定下周再看某个项目有没有发布新版。','In chat, ask the agent to find new sources, review missed articles or check next week for a new release.')}</p>
      </div>
    </section>
    <section class="downloads" id="download">
      <div class="heading"><h2>{t('下载 Rovin','Download Rovin')}</h2><a class="textlink" href="{home_url}install/">{t('安装与升级指南','Installation guide')}{icon('arrow')}</a></div>
      <div class="platforms">{downloads}</div>
      <div class="details"><a href="{GH}/releases/tag/{TAG}">{TAG} {icon('external')}</a>
        <a href="{FILES[3]}">{t('校验文件','Checksums')} · SHA-256</a>
        <a href="{home_url}guide/">{t('配置模型与自动采集','Configure models and collection')}{icon('arrow')}</a></div>
    </section>
    <section class="questions">
      <h2>{t('开始之前','Before you start')}</h2>
      <details open><summary>{t('需要订阅 AI 服务吗？','Do I need an AI subscription?')}</summary>
      <p>{t('阅读 RSS 原文不需要模型。AI 初筛可用自己的 API Key，研究可接入已有的 Codex、Claude Code、Cursor Agent 或通过 OpenCode 使用模型 API。新装默认暂停自动采集。','You can read RSS feeds without AI. For filtering, use your own API key. For research, connect Codex, Claude Code or Cursor Agent, or use a model API through OpenCode. Automatic collection starts paused.')}</p></details>
      <details><summary>{t('模型费用大约多少？','How much does filtering and research cost?')}</summary>
      <p>{t('按 2026 年 12 月的样本估算，每天用 Qwen Flash 初筛 2,000 组，加上 4 轮 DeepSeek Flash 研究，30 天模型费用约 ¥11–15。实际费用受定价、篇幅和缓存影响，不含额外对话、翻译、搜索和主机费用。','With Qwen Flash screening 2,000 story groups and DeepSeek Flash running four research sessions per day, our December 2026 sample came to an estimated $1.50–$2.00 for 30 days. Rates, length and cache hits matter. Extra chat, translation, search and hosting are excluded.')}
      <a href="{home_url}faq/">{t('查看估算依据','See the calculation')}</a></p></details>
      <details><summary>{t('哪些数据会离开主机？','What leaves my host?')}</summary>
      <p>{t('订阅、文章、笔记和聊天记录保存在自己的主机。使用云模型时，相关的文章、兴趣摘要或研究上下文可能发给所选服务商。','Feeds, articles, notes and chats are stored on your host. If you use cloud models, their providers may receive article text, interests or research context.')}
      <a href="{home_url}privacy/">{t('数据与隐私','Read the privacy guide')}</a></p></details>
    </section>"""


def webpage(en, page):
    lang = 'en' if en else 'zh-CN'
    other = 'zh-CN' if en else 'en'
    current = ORIGIN + route(en, page)
    start = route(en)
    title = (PAGES[page][en] + ' · Rovin' if page else
             ('Rovin — Self-hosted AI RSS reader and personal research agent' if en
              else 'Rovin · 自托管 AI RSS 阅读器与个人研究助手'))
    desc = DESCRIPTIONS[page][en]
    image = WEB + ('images/rovin-en.png' if en else 'images/rovin.png')
    schema = {
        '@context': 'https://schema.org', '@type': 'TechArticle' if page else 'SoftwareApplication',
        'url': current, 'name': title if page else 'Rovin', 'description': desc,
        'inLanguage': lang, 'image': image,
    }
    if page:
        schema.update(headline=title, isPartOf={'@type':'WebSite', 'name':'Rovin', 'url':ORIGIN + start})
    else:
        schema.update(applicationCategory='NewsApplication', operatingSystem=['Windows', 'Linux', 'Android'],
                      license=GH+'/blob/main/LICENSE', softwareVersion=TAG[1:], downloadUrl=FILES[:3],
                      sameAs=GH, offers={'@type':'Offer','price':'0','priceCurrency':'USD'})
    suffix = '' if page else f'<script defer src="{BASE}preview.js?v=2"></script>'
    nav = [('use-cases', '案例', 'Use cases'), ('guide', '指南', 'Guide'), ('faq', '费用', 'Costs')]
    navlinks = ''.join(f'<a href="{route(en,key)}">{english if en else zh}</a>' for key,zh,english in nav)
    if page:
        navlinks += f'<a href="{start}#download">{"Download" if en else "下载"}</a>'
    footer = [('privacy','隐私','Privacy'), ('architecture','架构','Architecture'),('changelog','更新记录','Releases')]
    footlinks = ''.join(f'<a href="{route(en,key)}">{english if en else zh}</a>' for key,zh,english in footer)
    return f"""<!DOCTYPE html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{escape(title)}</title>
<meta name="description" content="{escape(desc)}">
<meta name="theme-color" content="#fcfbf7">
{'<meta name="google-site-verification" content="i0BK1_Nj-l4AFommnF9VEK-Vtl2uxvGQvgeWh-0Gibo">' if not page and not en else ''}
<link rel="canonical" href="{current}">
<link rel="alternate" hreflang="zh-CN" href="{ORIGIN + route(False,page)}">
<link rel="alternate" hreflang="en" href="{ORIGIN + route(True,page)}">
<link rel="alternate" hreflang="x-default" href="{ORIGIN + route(True,page)}">
<link rel="describedby" href="{BASE}llms.txt" type="text/plain">
<meta property="og:type" content="{'article' if page else 'website'}">
<meta property="og:site_name" content="Rovin">
<meta property="og:locale" content="{'en_US' if en else 'zh_CN'}">
<meta property="og:title" content="{escape(title)}">
<meta property="og:description" content="{escape(desc)}">
<meta property="og:url" content="{current}">
<meta property="og:image" content="{image}">
<meta property="og:image:alt" content="{'Rovin on Windows and Android' if en else 'Rovin 的桌面端和手机端'}">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" type="image/svg+xml" href="{BASE}bird.svg">
<link rel="stylesheet" href="{BASE}paper.css">
<script type="application/ld+json">{json.dumps(schema,ensure_ascii=False)}</script>
{suffix}
</head>
<body>
<a class="skip" href="#main">{'Skip to content' if en else '跳至正文'}</a>
<header>
  <a class="brand" href="{start}"><img width="485" height="132" src="{BASE}masthead.svg" alt="Rovin"></a>
  <nav aria-label="{'Main' if en else '导航'}">{navlinks}</nav>
  <div class="tools">
    <a class="language" lang="{other}" hreflang="{other}" href="{route(not en,page)}">{icon('globe')}{'中文' if en else 'English'}</a>
    <a class="repo" href="{GH}" aria-label="GitHub">{icon('github')}<span>GitHub</span></a>
  </div>
</header>
<main id="main">{render_docs(en, page) if page else home(en)}</main>
<footer><a class="signature" href="{start}"><img src="{BASE}bird.svg" alt="" width="30" height="30">Rovin</a>
{footlinks}<a href="{BASE}llms.txt">llms.txt</a><a href="{GH}/blob/main/LICENSE">MIT {icon('external')}</a></footer>
</body></html>
"""


class Check(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []
        self.ids = set()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if 'id' in a:
            if a['id'] in self.ids:
                raise ValueError('Duplicate id ' + a['id'])
            self.ids.add(a['id'])
        for k in ('src', 'href', 'data-image', 'srcset'):
            if k in a:
                self.links.append(a[k].removeprefix(ORIGIN))


def build():
    for name in ('paper.css', 'preview.js', 'bird.svg'):
        shutil.copyfile(SITE / name, OUT / name)
    shutil.copyfile(REPO / 'llms.txt', OUT / 'llms.txt')
    images = REPO / 'docs/images'
    (OUT / 'images').mkdir()
    # Keep the printed logotype dark on the site's light paper.
    wordmark = re.sub('<style>.*?</style>', '', (images/'masthead.svg').read_text(encoding='utf8'))
    (OUT/'masthead.svg').write_text(wordmark, encoding='utf8')
    for stem in ('rovin','desktop-chat','desktop-stats'):
        for suffix in ('','-en'):
            name = f'{stem}{suffix}.png'
            shutil.copyfile(images/name, OUT/'images'/name)
            if PREVIEWS:
                mobile = f'{stem}{suffix}.webp'
                shutil.copyfile(PREVIEWS/mobile, OUT/'images'/mobile)
    pages = {}
    sitemap = ElementTree.Element('urlset', xmlns='http://www.sitemaps.org/schemas/sitemap/0.9')
    for en in (False, True):
        for page in ('', *PAGES):
            path = route(en, page)
            destination = OUT / path[len(BASE):] / 'index.html'
            destination.parent.mkdir(exist_ok=True, parents=True)
            html = webpage(en, page)
            dest = Check()
            dest.feed(html)
            pages[path] = dest
            destination.write_text(html, encoding='utf8')
            ElementTree.SubElement(ElementTree.SubElement(sitemap, 'url'), 'loc').text = ORIGIN + path
    ElementTree.ElementTree(sitemap).write(OUT/'sitemap.xml', encoding='utf-8', xml_declaration=True)
    (OUT/'robots.txt').write_text(f'User-agent: *\nAllow: /\nSitemap: {WEB}sitemap.xml\n', encoding='utf8')
    for path, doc in pages.items():
        for url in doc.links:
            if url.startswith('https://'):
                continue
            dest, _, fragment = unquote(url).partition('#')
            dest = dest.partition('?')[0] or path
            if dest in pages:
                if fragment and fragment not in pages[dest].ids:
                    raise ValueError(f'{path}: unknown anchor {url}')
            elif not dest.startswith(BASE) or not (OUT/dest[len(BASE):]).is_file():
                raise ValueError(f'{path}: unknown link {url}')
    print(f'{TAG}: {len(pages)} pages, all internal links resolved.')


if __name__ == '__main__':
    build()
