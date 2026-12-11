import tempfile
import unittest
import zipfile
from pathlib import Path

from build import EXE, backup_profile, steam_launch_options, steam_source


class LauncherTest(unittest.TestCase):
    def test_steam(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root).resolve() / 'Test Library/Slotbound.app'
            (app / EXE).parent.mkdir(parents=True)
            (app / EXE).touch()
            for source in [app, app / EXE]:
                self.assertEqual(steam_source([str(source)]), app)
            with self.assertRaises(ValueError):
                steam_source(['%command%'])
        self.assertTrue(steam_launch_options(False).endswith('" --steam %command%'))
        self.assertIn('--mute', steam_launch_options(True))

    def test_retention(self):
        with tempfile.TemporaryDirectory() as root:
            profile = Path(root)
            destination = profile / 'snapshots'
            for index in range(12):
                (profile / 'save_fallback.dat').write_text(str(index))
                backup_profile(profile, destination)
                backup_profile(profile, destination)
            archives = sorted(destination.glob('*.zip'))
            self.assertEqual(len(archives), 10)
            for index, path in enumerate(archives, start=2):
                with zipfile.ZipFile(path) as archive:
                    self.assertEqual(archive.read('save_fallback.dat').decode(), str(index))
