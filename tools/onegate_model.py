"""Instruction-level reference for the 27-bit single-cycle Digital design.

This model is independent of RTL scheduling and is also used to check Digital.
Data memory starts at zero; reset policy is documented in verilog/README.md.
"""
from dataclasses import dataclass, field
from pathlib import Path


def read_hex(path: Path) -> list[int]:
    lines = path.read_text(encoding="utf-8-sig").splitlines()
    if not lines or lines[0].strip() != "v2.0 raw":
        raise ValueError(f"{path}: expected Digital 'v2.0 raw' header")
    words = []
    for line in lines[1:]:
        for token in line.split("#", 1)[0].split():
            count, value = token.split("*", 1) if "*" in token else ("1", token)
            count, value = int(count), int(value, 16)
            if count < 1 or not 0 <= value < 1 << 27:
                raise ValueError(f"{path}: invalid word/repetition {token}")
            if len(words) + count > 256:
                raise ValueError(f"{path}: more than 256 words")
            words.extend([value] * count)
    if not words:
        raise ValueError(f"{path}: empty program")
    return words


def word(op: int, a: int = 0, b: int = 0, dst: int = 0) -> int:
    if not 0 <= op < 8 or any(not 0 <= value < 256 for value in (a, b, dst)):
        raise ValueError("Instruction fields out of range")
    return (op << 24) | (dst << 16) | (b << 8) | a


@dataclass
class Machine:
    pc: int = 0
    link: int = 0
    ram: int = 0
    windows: list[int] = field(default_factory=lambda: [0] * 8)

    def address(self, logical: int) -> int:
        if logical >= 0xc0:
            return self.windows[(logical - 0xc0) // 8] * 8 + logical % 8
        return logical

    def byte(self, address: int) -> int:
        return (self.ram >> address) & 255

    def step(self, instruction: int) -> tuple[int, int, int]:
        op = instruction >> 24
        a, b, dst = (instruction >> shift & 255 for shift in (0, 8, 16))
        write, address, data = 0, 0, 0
        if op in (1, 2):
            address = self.address(dst)
            data = 1 - (((self.ram >> self.address(a)) & 1) &
                        ((self.ram >> self.address(b)) & 1))
            self.ram = (self.ram & ~(1 << address)) | (data << address)
            write = 1
        if op in (3, 4):
            offset = 0 if op == 3 else 4
            self.windows[offset:offset + 4] = [instruction >> (4 * i) & 15 for i in range(4)]
        if op == 3:
            self.link = (self.pc + 1) % 256
            self.pc = dst
        elif op == 2:
            self.pc = self.link
        elif op != 0:
            self.pc = (self.pc + 1) % 256
        return write, address, data


def trace(program: list[int], limit: int = 2000, bounded: bool = False):
    memory = program + [0] * (256 - len(program))
    machine = Machine()
    rows = []
    retired = 0
    while retired < limit and memory[machine.pc] >> 24 != 0:
        before = machine.pc
        instruction = memory[before]
        write, address, data = machine.step(instruction)
        rows.append((instruction, before, write, address, data, machine.pc, machine.link,
                     sum(row << (4 * i) for i, row in enumerate(machine.windows)),
                     machine.ram, int(memory[machine.pc] >> 24 == 0)))
        retired += 1
    if memory[machine.pc] >> 24 != 0:
        if not bounded:
            raise ValueError(f"Program did not halt in {limit} cycles")
    else:
        # Verify PC, memory and control stay stable with further clock edges.
        for _ in range(3):
            rows.append((memory[machine.pc], machine.pc, 0, 0, 0, machine.pc,
                         machine.link, sum(row << (4 * i) for i, row in enumerate(machine.windows)),
                         machine.ram, 1))
    return machine, rows, retired
