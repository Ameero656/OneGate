import sys
from pathlib import Path
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from onegate_model import Machine, read_hex, trace, word


class ModelTests(unittest.TestCase):
    def load(self, text):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "input.hex"
            path.write_text(text, encoding="utf-8")
            return read_hex(path)

    def test_digital_repetition_and_comments(self):
        self.assertEqual(self.load("v2.0 raw\n2*1000000 # hello\n0\n"), [0x1000000, 0x1000000, 0])

    def test_bad_program_inputs(self):
        for text in ("", "v3.0 hex\n0", "v2.0 raw\n", "v2.0 raw\n8000000",
                     "v2.0 raw\n257*0", "v2.0 raw\n0*0", "v2.0 raw\n-1"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                self.load(text)

    def test_instruction_field_overflow(self):
        for fields in ((8, 0, 0, 0), (1, 256, 0, 0), (1, 0, -1, 0)):
            with self.assertRaises(ValueError):
                word(*fields)

    def test_alias_reads_old_value(self):
        cpu = Machine(ram=1 << 16)
        cpu.step(word(1, 16, 16, 16))
        self.assertEqual(cpu.ram, 0)

    def test_nonhalting_program_is_rejected(self):
        with self.assertRaises(ValueError):
            trace([word(3)], limit=5)


if __name__ == "__main__":
    unittest.main()
