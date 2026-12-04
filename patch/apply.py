#!/usr/bin/env python3
"""Adds silent auto-update to an upstream Wireless Battery source tree.

usage: apply.py <upstream-dir> <version>      version = X.Y.Z.R (upstream X.Y.Z + our patch revision R)

Every edit is anchored on a line of upstream code. If upstream changes that line, the script stops with
"PATCH FAILED" and the build fails, so a release without the updater is never published.
"""
import io
import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def fail(msg):
    sys.exit('PATCH FAILED: ' + msg)


def read(up, rel):
    with io.open(os.path.join(up, rel), encoding='utf-8', newline='') as f:
        return f.read()


def write(up, rel, text):
    with io.open(os.path.join(up, rel), 'w', encoding='utf-8', newline='') as f:
        f.write(text)


def one(pattern, text, what):
    found = list(re.finditer(pattern, text, re.M))
    if len(found) != 1:
        fail('%s: expected 1 match, found %d' % (what, len(found)))
    return found[0]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    up, version = sys.argv[1], sys.argv[2]
    if not re.fullmatch(r'\d+\.\d+\.\d+\.\d+', version):
        fail('bad version ' + version)

    if not os.path.isfile(os.path.join(up, 'installer/BatteryHub.iss')):
        if os.path.isfile(os.path.join(up, 'installer/WirelessBattery.iss')):
            from legacy_apply import main as legacy_main
            return legacy_main()
        fail('unrecognized installer layout')

    # 1. Our files.
    for name in ('tk_update.h', 'tk_update.cpp'):
        shutil.copyfile(os.path.join(HERE, name), os.path.join(up, 'src', name))
    write(up, 'src/tk_version.h', '#pragma once\n#define TK_VERSION_W L"%s"\n' % version)
    shutil.copyfile(os.path.join(HERE, 'TK_MODIFICATIONS.txt'), os.path.join(up, 'TK_MODIFICATIONS.txt'))

    # 2. src/main.cpp: include, menu item, menu command, start.
    s = read(up, 'src/main.cpp')
    if 'tkupdate::' in s:
        fail('src/main.cpp is already patched')
    nl = '\r\n' if '\r\n' in s else '\n'
    if re.search(r'\b950\b', s):
        fail('menu id 950 is used upstream, pick another TK_ID_AUTOUPDATE')

    head = s[:s.index('namespace {')]
    inc = list(re.finditer(r'^#include "[^"\n]+"[ \t]*(?=\r?$)', head, re.M))
    if not inc:
        fail('no local #include in src/main.cpp')
    p = inc[-1].end()
    s = s[:p] + nl + '#include "tk_update.h"  // mytoolkit.ru build: silent auto-update' + s[p:]

    m = one(r'^([ \t]*)AppendMenuW\((\w+),[^\n]*T\(L"Start with Windows"\)\);[ \t]*(?=\r?$)', s, 'menu "Start with Windows"')
    indent, menu = m.group(1), m.group(2)
    line = ('%sif (tkupdate::Available()) AppendMenuW(%s, MF_STRING | (tkupdate::Enabled() ? MF_CHECKED : 0), '
            'tkupdate::TK_ID_AUTOUPDATE, T(L"Update automatically"));' % (indent, menu))
    s = s[:m.end()] + nl + line + s[m.end():]

    m = one(r'^([ \t]*)case ID_EXIT:', s, 'case ID_EXIT')
    line = '%scase tkupdate::TK_ID_AUTOUPDATE: tkupdate::SetEnabled(!tkupdate::Enabled()); break;' % m.group(1)
    s = s[:m.start()] + line + nl + s[m.start():]

    m = one(r'^([ \t]*)g_worker = CreateThread\([^\n]*\);[ \t]*(?=\r?$)', s, 'worker thread start')
    s = s[:m.end()] + nl + m.group(1) + 'tkupdate::Start();' + s[m.end():]
    write(up, 'src/main.cpp', s)

    # 3. The Toolkit build uses only its existing signed feed, not the author's updater.
    block = (r'^([ \t]*)AppendMenuW\(m, MF_STRING \| \(updates::Busy'
             r'[^\n]*\n[ \t]*UINT updateFlags[^\n]*\n[^\n]*\n'
             r'[ \t]*AppendMenuW\(m, updateFlags, ID_AUTO_UPDATE,[^\n]*\n')
    m = one(block, s, 'upstream update menu')
    s = s[:m.start()] + s[m.end():]
    for pattern in (
        r'^[ \t]*icons\.Set\(m, ID_UPDATE,[^\n]*\n',
        r'^[ \t]*case ID_UPDATE:[^\n]*\n',
        r'^[ \t]*case ID_AUTO_UPDATE:[^\n]*\n',
        r'^[ \t]*updates::Initialize\(\);[^\n]*\n',
    ):
        m = one(pattern, s, 'upstream updater hook')
        s = s[:m.start()] + s[m.end():]
    m = one(r'updates::Tick\(h\);', s, 'upstream updater timer')
    s = s[:m.start()] + s[m.end():]
    write(up, 'src/main.cpp', s)

    # 4. Accept the flag sent by 1.0.8.1. Use upstream IsUpdate semantics to keep
    # the existing autostart choice and migrate it to BatteryHub.exe.
    iss_path = 'installer/BatteryHub.iss'
    iss = read(up, iss_path)
    nl = '\r\n' if '\r\n' in iss else '\n'
    license_line = next((line for line in iss.splitlines() if line.startswith(r'Source: "{#Root}\LICENSE";')), '')
    if not license_line:
        fail('missing installer license')
    iss = iss.replace(license_line, license_line + nl +
                      r'Source: "{#Root}\TK_MODIFICATIONS.txt"; DestDir: "{app}"; Flags: ignoreversion', 1)
    old = "Result := ExpandConstant('{param:WBUPDATE|0}') = '1';"
    if iss.count(old) != 1:
        fail('unexpected installer IsUpdate')
    iss = iss.replace(old, "Result := ExpandConstant('{param:TKUPDATE|0}') = '1';")
    m = one(r'^\[Run\][ \t]*(?=\r?$)', iss, 'installer [Run]')
    iss = (iss[:m.end()] + nl + r'Filename: "{app}\BatteryHub.exe"; Flags: nowait; Check: IsUpdate' + iss[m.end():])
    write(up, iss_path, iss)

    # 5. Russian menu text (other languages show the English one until translated).
    ru = read(up, 'lang/ru.txt')
    nl = '\r\n' if '\r\n' in ru else '\n'
    if not re.search(r'^Update automatically\s*=', ru, re.M):
        if not ru.endswith(nl):
            ru += nl
        ru += 'Update automatically = Обновлять автоматически' + nl
    write(up, 'lang/ru.txt', ru)

    print('patched %s as %s' % (up, version))


if __name__ == '__main__':
    main()
