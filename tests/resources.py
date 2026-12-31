#!/usr/bin/env python3
"""Checks the names of icons and other resources in the code, because GTK leaves a button empty without a warning.

Usage: resources.py PROJECT_DIR
"""

import re
import sys
import unittest
import xml.etree.ElementTree as ElementTree
from pathlib import Path

PROJECT = Path(sys.argv.pop(1)).resolve()

# These come with GTK, libadwaita or the icon theme
SYSTEM_ICONS = set('''
    adw-external-link dialog-error dialog-information display-brightness document-open document-save document-send
    edit-copy folder-download folder-open go-next go-previous image-missing list-add object-select open-menu pan-down
    sidebar-show system-search text-x-generic user-trash view-grid zoom-original
'''.split())


def bundled():
    lists = [*PROJECT.glob('src/*.gresource.xml'), *PROJECT.glob('data/*.gresource.xml.in')]
    return {f"{group.get('prefix')}/{file.text}"
            for path in lists for group in ElementTree.parse(path).getroot() for file in group}


def icon_name(path):
    return Path(path).name.removesuffix('-symbolic.svg')


class Resources(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bundled = bundled()
        cls.icons = {icon_name(path) for path in cls.bundled if path.endswith('-symbolic.svg')}
        sources = [*PROJECT.glob('src/**/*.vala'), *PROJECT.glob('src/**/*.blp'), PROJECT / 'data/style.css']
        cls.code = '\n'.join(path.read_text() for path in sources)
        cls.root = re.search(r"^ROOT_PATH = '(.+)'$", (PROJECT / 'meson.build').read_text(), re.MULTILINE)[1]

    def test_icons_exist(self):
        used = set(re.findall(r'([a-z0-9][a-z0-9-]*)-symbolic\b', self.code))
        self.assertGreater(len(used), 40)
        self.assertEqual(used - self.icons - SYSTEM_ICONS, set(), 'Icons that are not bundled')
        self.assertEqual(self.icons - used, set(), 'Bundled icons that nothing uses')
        self.assertEqual(SYSTEM_ICONS - used, set(), 'System icons that nothing uses')

    def test_icon_files_are_bundled(self):
        files = {icon_name(path) for path in PROJECT.glob('src/icons/scalable/actions/*.svg')}
        self.assertEqual(files ^ self.icons, set())

    def test_paths_exist(self):
        paths = set(re.findall(rf'"(?:resource://)?({self.root}/[^"]+)"', self.code))
        paths |= {self.root + end for end in re.findall(r'ROOT_PATH \+ "([^"]+)"', self.code)}
        paths.discard(self.root + '/Daemon')  # The D-Bus path of the background service
        self.assertGreater(len(paths), 20)
        # Some are folders
        missing = {path for path in paths
                   if path not in self.bundled and not any(name.startswith(path.rstrip('/') + '/') for name in self.bundled)}
        self.assertEqual(missing, set())

    def test_preset_images_have_thumbnails(self):
        images = set(re.findall(r'^ +"(.+/images/[^"]+)",$', (PROJECT / 'src/app-constants.vala').read_text(), re.MULTILINE))
        self.assertGreater(len(images), 5)
        self.assertEqual({path.replace('/images/', '/images/thumbnails/') for path in images} - self.bundled, set())


if __name__ == '__main__':
    unittest.main()
