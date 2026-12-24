#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Check that the user manual (docs/manual/) covers the whole app, in both languages.

The manual is outside the app: this script reads the app's sources and the manual
and changes neither. It fails when

- a screen, an app-wide sheet, a Settings section, a menu item or a parity area
  (a `## ` of docs/agent-ui-parity.md) has no row in docs/manual/COVERAGE.md;
- a section's row (its `## Sections`) names a hand tag that is not in the app's code;
- a row's chapter or heading does not exist, or its label is not in the string
  catalogue, or is not named in that chapter — in English in en/, in French in fr/;
- a keyboard shortcut is not in the shortcuts appendix;
- en/ and fr/ differ in files, in their headings' levels, in their numbered steps,
  or in the pictures they show;
- a relative link, an anchor or a picture does not resolve.

Run from anywhere: python3 scripts/manual-coverage.py
"""
import functools
import json
import os
import re
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANUAL = os.path.join(ROOT, 'docs', 'manual')
LANGS = ('en', 'fr')
SHORTCUTS_CHAPTER = 'a-shortcuts-and-menus.md'
PICTURE_LIMIT = 400 * 1024

problems = []


def problem(text):
    problems.append(text)


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding='utf-8') as f:
        return f.read()


# --- The app's inventory, from its sources -----------------------------------

def enum_cases(source, enum_name):
    """The names of every `case` of the enum, from the lines of its own body."""
    start = re.search(r'\benum ' + enum_name + r'\b[^{]*\{', source)
    if not start:
        sys.exit(f'manual-coverage: no `enum {enum_name}` in the source: it moved')
    # Comments and strings blanked, so their braces and commas do not count.
    body = re.sub(r'"(?:\\.|[^"\\\n])*"|/\*.*?\*/|//[^\n]*', ' ', source[start.end():], flags=re.S)
    depth, declarations, current = 0, [], ''
    for line in body.splitlines():
        if depth == 0 and (current or re.match(r'\s*(indirect\s+)?case\s', line)):
            current += ' ' + line.strip()
            if not current.endswith(',') and current.count('(') == current.count(')'):
                declarations.append(current)
                current = ''
        depth += line.count('{') - line.count('}')
        if depth < 0:
            break
    cases = []
    for declaration in declarations:
        names = re.sub(r'^\s*(indirect\s+)?case\s+', '', declaration)
        while '(' in names:     # associated values have commas of their own
            names, replaced = re.subn(r'\([^()]*\)', '', names)
            if not replaced:
                break
        found = (re.match(r'\s*`?(\w+)', one) for one in names.split(','))
        cases += [name.group(1) for name in found if name]
    if not cases:
        sys.exit(f'manual-coverage: no case found in `enum {enum_name}`')
    return cases


def menu_items():
    source = read('Verbinal', 'VerbinalApp.swift')
    commands = (source[source.index('.commands {'):source.index('Settings {')]
                + read('Verbinal', 'OpenFiles', 'OpenFilesCommands.swift'))
    return (re.findall(r'CommandMenu\("([^"]+)"\)', commands)
            + re.findall(r'Button\("([^"]+)"\)', commands))


KEYS = {'return': '↩', 'delete': '⌫', 'escape': 'Esc', 'tab': '⇥', 'space': 'Space',
        'upArrow': '↑', 'downArrow': '↓', 'leftArrow': '←', 'rightArrow': '→'}
MODIFIERS = (('control', '⌃'), ('option', '⌥'), ('shift', '⇧'), ('command', '⌘'))


def shortcuts():
    """Every .keyboardShortcut of the Mac app, as the manual writes it (⌥⌘1)."""
    found = {}
    for folder, _, files in os.walk(os.path.join(ROOT, 'Verbinal')):
        if os.sep + 'iOS' in folder:
            continue
        for name in files:
            if not name.endswith('.swift'):
                continue
            path = os.path.join(folder, name)
            with open(path, encoding='utf-8') as f:
                text = f.read()
            for m in re.finditer(r'\.keyboardShortcut\(((?:[^()]|\([^()]*\))*)\)', text):
                args = m.group(1)
                if 'defaultAction' in args or 'cancelAction' in args:
                    continue
                # Held only under a condition: `when ? KeyboardShortcut(.escape, modifiers: []) : nil`.
                held = re.search(r'\bKeyboardShortcut\(((?:[^()]|\([^()]*\))*)\)', args)
                if held:
                    args = held.group(1)
                key = re.match(r'\s*(?:KeyEquivalent\()?\s*(?:"([^"]+)"|\.(\w+))', args)
                if not key:
                    problem(f'{os.path.relpath(path, ROOT)}: cannot read the key of .keyboardShortcut({args})')
                    continue
                key = key.group(1).upper() if key.group(1) else KEYS.get(key.group(2), key.group(2))
                mods = re.search(r'modifiers:\s*(\[[^\]]*\]|\.\w+)', args)
                mods = mods.group(1) if mods else '.command'
                combo = ''.join(sym for word, sym in MODIFIERS if '.' + word in mods) + key
                found.setdefault(combo, os.path.relpath(path, ROOT))
    return found


def parity_areas():
    return re.findall(r'^## (.+)$', read('docs', 'agent-ui-parity.md'), re.M)


def catalogue():
    """{key: (English, French)}: a semantic key (`Wf_TemplatesHeader`) has its
    English as a localization; any other key is its own English."""
    strings = json.loads(read('Verbinal', 'Resources', 'Localizable.xcstrings'))['strings']
    words = {}
    for key, entry in strings.items():
        units = {lang: entry.get('localizations', {}).get(lang, {}).get('stringUnit') for lang in LANGS}
        # English is the key itself when it has no unit; French is then missing,
        # unless the string is one that is not translated at all.
        untranslated = None if entry.get('shouldTranslate', True) else key
        words[key] = (units['en']['value'] if units['en'] else key,
                      units['fr']['value'] if units['fr'] else untranslated)
    return words


def code_strings():
    """Every string literal of the app's Swift sources."""
    found = set()
    for folder, _, files in os.walk(os.path.join(ROOT, 'Verbinal')):
        for name in files:
            if name.endswith('.swift'):
                with open(os.path.join(folder, name), encoding='utf-8') as f:
                    found.update(re.findall(r'"([A-Za-z][\w.]*)"', f.read()))
    return found


# --- The manual ----------------------------------------------------------------

def slug(heading):
    """GitHub's anchor for a heading."""
    text = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', heading.strip().lower())
    # Emphasis marks go; an underscore inside a name stays.
    text = re.sub(r'(?<!\w)_+(?=\w)|(?<=\w)_+(?!\w)', '', text)
    text = ''.join(c for c in text if c in ' -_' or unicodedata.category(c)[0] in 'LN')
    return text.replace(' ', '-')


@functools.lru_cache(maxsize=None)
def chapter(lang, name):
    path = os.path.join(MANUAL, lang, name)
    if not os.path.exists(path):
        return None
    with open(path, encoding='utf-8') as f:
        return f.read()


def without_fences(text):
    return re.sub(r'```.*?```', '', text, flags=re.S)


def without_code(text):
    """No fenced blocks and no code spans: what is in them is not Markdown."""
    return re.sub(r'(`+)(?:(?!\n\s*\n).)+?\1', '', without_fences(text), flags=re.S)


def headings(text):
    return re.findall(r'^(#{1,6}) (.+?)\s*$', without_fences(text), re.M)


@functools.lru_cache(maxsize=None)
def anchors(path):
    with open(path, encoding='utf-8') as f:
        text = f.read()
    seen, out = {}, set()
    for _, h in headings(text):
        s = slug(h)
        n = seen.get(s, 0)
        out.add(s if n == 0 else f'{s}-{n}')
        seen[s] = n + 1
    return out


def coverage_rows():
    """COVERAGE.md tables: {section: [(item, label, chapter, heading)]}."""
    text = read('docs', 'manual', 'COVERAGE.md')
    rows, section = {}, None
    for line in text.splitlines():
        m = re.match(r'^## (.+)$', line)
        if m:
            section = m.group(1).strip()
            rows[section] = []
            continue
        cells = []
        if line.startswith('|'):
            inner = re.sub(r'^\||(?<!\\)\|$', '', line.strip())
            cells = [c.strip().replace('\\|', '|') for c in re.split(r'(?<!\\)\|', inner)]
        if len(cells) == 4 and section and not set(cells[0]) <= set('-: ') and cells[0] != 'Item':
            item, label, chap, head = (c.strip('`') for c in cells)
            rows[section].append((item, label, chap, head))
    return rows


def check_rows(section, wanted, rows, words, need_label=True, every=True):
    """`every`: each of `wanted` must have a row. A row's item must be one of
    `wanted` either way."""
    by_item = {}
    for row in rows.get(section, []):
        if row[0] in by_item:
            problem(f'COVERAGE.md ▸ {section}: `{row[0]}` has more than one row')
        by_item[row[0]] = row
    for item in wanted if every else ():
        if item not in by_item:
            problem(f'COVERAGE.md ▸ {section}: no row for `{item}`')
    for item, label, chap, head in rows.get(section, []):
        if item not in wanted:
            problem(f'COVERAGE.md ▸ {section}: `{item}` is not in the app any more' if every
                    else f'COVERAGE.md ▸ {section}: `{item}` is not a hand tag in the app\'s code')
        en = chapter('en', chap)
        if en is None:
            problem(f'COVERAGE.md ▸ {section} ▸ {item}: no chapter en/{chap}')
            continue
        if head and head not in [h for _, h in headings(en)]:
            problem(f'COVERAGE.md ▸ {section} ▸ {item}: en/{chap} has no heading "{head}"')
        if not need_label or not label or label == '—':
            continue
        if label not in words:
            problem(f'COVERAGE.md ▸ {section} ▸ {item}: "{label}" is not in Localizable.xcstrings')
            continue
        for lang, said in zip(LANGS, words[label]):
            text = chapter(lang, chap) or ''
            if said is None:
                problem(f'"{label}" has no French in Localizable.xcstrings ({section} ▸ {item})')
            elif said not in text:
                problem(f'{lang}/{chap} does not name "{said}" ({section} ▸ {item})')


def check_shortcuts():
    found = sorted(shortcuts().items())
    for lang in LANGS:
        text = chapter(lang, SHORTCUTS_CHAPTER) or ''
        for combo, where in found:
            if combo not in text:
                problem(f'{lang}/{SHORTCUTS_CHAPTER} has no {combo} (used in {where})')


def shape(text):
    body = without_fences(text)
    return ([len(level) for level, _ in headings(text)],
            len(re.findall(r'^\s*\d+\. ', body, re.M)),
            [os.path.basename(p) for p in re.findall(r'!\[[^\]]*\]\(([^)\s]+)', body)])


def check_languages():
    files = {lang: sorted(f for f in os.listdir(os.path.join(MANUAL, lang)) if f.endswith('.md'))
             for lang in LANGS}
    if files['en'] != files['fr']:
        problem(f'en/ and fr/ have different files: {sorted(set(files["en"]) ^ set(files["fr"]))}')
    for name in sorted(set(files['en']) & set(files['fr'])):
        en, fr = shape(chapter('en', name)), shape(chapter('fr', name))
        for what, a, b in (('heading levels', en[0], fr[0]), ('numbered steps', en[1], fr[1]),
                           ('pictures', en[2], fr[2])):
            if a != b:
                problem(f'{name}: en and fr differ in {what}: {a} ≠ {b}')


def check_links():
    for folder, _, files in os.walk(MANUAL):
        for name in files:
            if not name.endswith('.md'):
                continue
            path = os.path.join(folder, name)
            with open(path, encoding='utf-8') as f:
                text = without_code(f.read())
            for m in re.finditer(r'(!?)\[[^\]]*\]\(([^)\s]+)\)', text):
                picture, target = m.group(1), m.group(2)
                if re.match(r'[a-zA-Z][a-zA-Z0-9+.-]*:', target):
                    continue
                file_part, _, anchor = target.partition('#')
                where = os.path.normpath(os.path.join(folder, file_part)) if file_part else path
                rel = os.path.relpath(path, ROOT)
                if not os.path.exists(where):
                    problem(f'{rel}: {"picture" if picture else "link"} {target} does not resolve')
                    continue
                if picture and os.path.getsize(where) > PICTURE_LIMIT:
                    problem(f'{rel}: picture {target} is over {PICTURE_LIMIT // 1024} KB')
                if anchor and where.endswith('.md') and anchor not in anchors(where):
                    problem(f'{rel}: no heading for #{anchor} in {os.path.relpath(where, ROOT)}')


def main():
    words = catalogue()
    rows = coverage_rows()
    app_modes = read('Verbinal', 'Models', 'AppMode.swift')
    settings = read('Verbinal', 'Settings', 'Shared', 'SettingsSection.swift')
    check_rows('Screens', enum_cases(app_modes, 'AppMode'), rows, words)
    app_state = read('Verbinal', 'ViewModels', 'AppState.swift')
    check_rows('Sheets', enum_cases(app_state, 'ActiveSheet'), rows, words)
    check_rows('Settings', enum_cases(settings, 'SettingsSection'), rows, words)
    check_rows('Menus', menu_items(), rows, words)
    check_rows('Interaction areas', parity_areas(), rows, words, need_label=False)
    # A section's tag is a literal in the code; not every tag is a section.
    check_rows('Sections', code_strings(), rows, words, every=False)
    check_shortcuts()
    check_languages()
    check_links()
    if problems:
        print(f'The manual is not complete — {len(problems)} problem(s):')
        for p in problems:
            print('  - ' + p)
        sys.exit(1)
    print('The manual covers the app, in English and French.')


if __name__ == '__main__':
    main()
