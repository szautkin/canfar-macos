#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Make the user manual's website readable by AI agents, after `mkdocs build`.

Writes, into the built site:

- /llms.txt: the index agents look for (llmstxt.org): what the manual is, and each chapter, in
  English and French, with one line on it and a link to its Markdown;
- /llms-full.txt: the whole manual, English then French, in one Markdown file;
- /<lang>/<chapter>.md: the Markdown of each page, next to its HTML.

Run from anywhere: python3 scripts/manual-llms.py [site]   (default: site)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANUAL = os.path.join(ROOT, 'docs', 'manual')
LANGS = (('en', 'English'), ('fr', 'Français'))
FENCE = re.compile(r'(```.*?```)', re.S)


def config(path, pattern, what):
    """The first group of `pattern` in a file of the repository, or a message saying what is missing."""
    with open(os.path.join(ROOT, path), encoding='utf-8') as f:
        found = re.search(pattern, f.read(), re.M)
    if not found:
        sys.exit(f'manual-llms: no {what} in {path}')
    return found.group(1)


def site_url():
    return config('mkdocs.yml', r'^site_url:\s*(\S+)', 'site_url').rstrip('/') + '/'


def social_link(name):
    """The link of an `extra.social` entry, by the start of its name."""
    return config('mkdocs.yml', r'link:\s*(\S+)\s*\n\s*name:\s*' + re.escape(name), f'social link "{name}"')


def chapters(lang):
    """The chapters mkdocs.yml's nav publishes, in its order."""
    with open(os.path.join(ROOT, 'mkdocs.yml'), encoding='utf-8') as f:
        names = re.findall(r'^\s*-\s+(?:[^:\n]+:\s+)?' + lang + r'/([\w-]+\.md)\s*$', f.read(), re.M)
    if not names:
        sys.exit(f'manual-llms: mkdocs.yml\'s nav lists no {lang} chapter')
    for name in names:
        with open(os.path.join(MANUAL, lang, name), encoding='utf-8') as f:
            yield name, f.read()


def title_of(markdown, name):
    found = re.search(r'^# (.+)$', FENCE.sub('', markdown), re.M)
    if not found:
        sys.exit(f'manual-llms: {name} has no "# " heading')
    return found.group(1)


def summary(markdown):
    """The chapter's first paragraph, as one line."""
    for block in re.split(r'\n\s*\n', markdown):
        block = block.strip()
        if block and not block.startswith(('#', '!', '|', '-', '```')) and not re.match(r'\d+\. ', block):
            text = re.sub(r'\[([^\]]+)\]\([^)]+\)', r'\1', ' '.join(block.split()))
            return re.sub(r'\*\*([^*]+)\*\*', r'\1', text)
    return ''


def absolute(markdown, lang, base):
    """Links and pictures of a chapter, made absolute for a file at the site's root.
    Fenced code is an example, not a link: it stays."""
    parts = FENCE.split(markdown)
    parts[::2] = [absolute_prose(part, lang, base) for part in parts[::2]]
    return ''.join(parts)


def absolute_prose(markdown, lang, base):
    markdown = re.sub(r'\]\(\.\./images/', f']({base}images/', markdown)
    markdown = re.sub(r'\]\(\.\./(en|fr)/([\w-]+)\.md', lambda m: f']({base}{m.group(1)}/{m.group(2)}.md', markdown)
    return re.sub(r'\]\(([\w-]+)\.md', lambda m: f']({base}{lang}/{m.group(1)}.md', markdown)


def main():
    site = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'site'))
    base = site_url()
    agents = config('mkdocs.yml', r'^repo_url:\s*(\S+)', 'repo_url').rstrip('/') + '/blob/main/AGENTS.md'
    windows = social_link('Verbinal for Windows')
    linux = social_link('Verbinal for Linux')
    version = config('project.yml', r'^\s*MARKETING_VERSION:\s*"?([\d.]+)', 'MARKETING_VERSION')
    index = [
        '# Verbinal for macOS: user manual',
        '',
        '> The manual of Verbinal for macOS, the Mac app for the Canadian Astronomy Data Centre (CADC) and the '
        'CANFAR science platform: archive search, FITS and cube viewers, VOSpace storage, sessions, batch jobs, '
        f'Remote Compute, and working with an AI assistant over MCP. In English and French, for Verbinal {version}.',
        '',
        f'Verbinal for Windows ({windows}) and for Linux ({linux}) are separate apps; their manuals will come later.',
        '',
        'Each chapter below links its Markdown. The same page as HTML is at the same address, without `.md`. '
        f'To connect an AI agent to Verbinal itself, read [AGENTS.md]({agents}).',
        '',
    ]
    full = []
    for lang, language in LANGS:
        index += [f'## {language}', '']
        os.makedirs(os.path.join(site, lang), exist_ok=True)
        for name, markdown in chapters(lang):
            title = title_of(markdown, f'{lang}/{name}')
            with open(os.path.join(site, lang, name), 'w', encoding='utf-8') as f:
                f.write(markdown)
            index.append(f'- [{title}]({base}{lang}/{name}): {summary(markdown)}')
            full.append(absolute(markdown, lang, base).strip())
        index.append('')
    index += ['## Optional', '', f'- [The whole manual in one file]({base}llms-full.txt)',
              f'- [Connecting an AI agent to Verbinal]({agents})', '']
    with open(os.path.join(site, 'llms.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(index))
    with open(os.path.join(site, 'llms-full.txt'), 'w', encoding='utf-8') as f:
        f.write('\n\n---\n\n'.join(full) + '\n')
    print(f'llms.txt, llms-full.txt and {len(full)} Markdown pages in {os.path.relpath(site, ROOT)}')


if __name__ == '__main__':
    main()
