"""Convert Digital raw hex to a 256-word image accepted by $readmemh."""
import argparse
from pathlib import Path
from onegate_model import read_hex

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    program = read_hex(args.input)
    args.output.write_text("".join(f"{w:07x}\n" for w in program + [0] * (256 - len(program))), encoding="ascii")
