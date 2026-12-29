from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'dot_local/bin/executable_notes_count'


class NotesCountTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)

    def run_notes_count(self, *args):
        return subprocess.run(['bash', SCRIPT, *args], cwd=self.root,
                              capture_output=True, text=True, timeout=10)

    def test_spaced_path_counts_matching_lines_in_pattern_order(self):
        notes = self.root / '-notes with spaces'
        notes.mkdir()
        (notes / 'file with spaces.txt').write_text('FIXME\nTODO TODO\nTODO\nTODOISH\n')

        result = self.run_notes_count(notes.name)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, 'TODO: 2\nFIXME: 1\n')
        self.assertEqual(result.stderr, '')

    def test_default_directory_without_matches_is_silent(self):
        (self.root / 'plain.txt').write_text('nothing to count\n')

        result = self.run_notes_count()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, '')
        self.assertEqual(result.stderr, '')

    def test_missing_path_is_an_error(self):
        result = self.run_notes_count('missing notes')

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, '')
        self.assertIn('missing notes', result.stderr)
