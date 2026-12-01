"""Verification workloads, not a replacement for the team's assembler/macros."""
import random
from onegate_model import word


def callable_program(main, body):
    # Relocate a single leaf function, leaving HALT after the caller.
    target = len(main) + 1
    main = [(ins & 0xff00ffff) | target << 16 if ins >> 24 == 3 else ins for ins in main]
    return main + [0] + body


def directed():
    yield "alias", [word(1, 0, 0, 1), word(1, 0, 1, 0x10),
                    word(1, 0x10, 0x10, 0x10), word(1, 0x10, 0, 0x11), 0], None
    yield "reserved", [word(op, 0xff, 0xff, 0xff) for op in (5, 6, 7)] + [0], None
    wrap = [word(3, dst=254)] + [0] * 253 + [word(1, 0, 0, 0x10), word(1, 0x10, 0x10, 0x11)]
    yield "pc_wrap", wrap, 4
    for rotation in range(16):
        rng = random.Random(rotation)
        main = [word(1, rng.randrange(192), rng.randrange(192), rng.randrange(2, 192)) for _ in range(50)]
        packed = sum(((rotation + slot) % 16) << (slot * 4) for slot in range(8))
        main += [word(4, packed >> 16 & 255, packed >> 24 & 255), word(3, packed & 255, packed >> 8 & 255)]
        body = []
        for slot in range(8):
            address = 0xc0 + slot * 8 + (rotation + slot) % 8
            body += [word(1, address, address, 0x80 + slot), word(1, 0x80 + slot, address, address)]
        body[-1] = (body[-1] & 0xffffff) | 2 << 24
        yield f"windows_{rotation:02d}", callable_program(main, body), None
    for seed in range(16):
        rng = random.Random(1000 + seed)
        main = [word(1, 0, 0, 1)]
        for _ in range(50):
            main.append(word(1, rng.randrange(256), rng.randrange(256), rng.randrange(256)))
            if rng.randrange(5) == 0:
                op = rng.choice((3, 4))
                main.append(word(op, rng.randrange(256), rng.randrange(256)))
        body = [word(1, rng.randrange(256), rng.randrange(256), rng.randrange(256)) for _ in range(8)]
        body[-1] = (body[-1] & 0xffffff) | 2 << 24
        yield f"random_{seed:02d}", callable_program(main, body), None


def add8(a, b, carry):
    program = [word(1, 0, 0, 1)]
    for base, value, bits in ((0x10, a, 8), (0x18, b, 8), (0x40, carry, 1)):
        for bit in range(bits):
            source = 0 if value >> bit & 1 else 1
            program.append(word(1, source, source, base + bit))
    for bit in range(8):
        left, right, cin = 0x10 + bit, 0x18 + bit, 0x40
        # Nine-NAND full adder. Carry is read before its destination is updated.
        for x, y, dst in ((left, right, 0xa0), (left, 0xa0, 0xa1),
                          (right, 0xa0, 0xa2), (0xa1, 0xa2, 0xa3),
                          (0xa3, cin, 0xa4), (0xa3, 0xa4, 0xa5),
                          (cin, 0xa4, 0xa6), (0xa5, 0xa6, 0x20 + bit),
                          (0xa0, 0xa4, cin)):
            program.append(word(1, x, y, dst))
    return program + [0]


def additions():
    values = [(0, 0, 0), (255, 1, 0), (255, 255, 0), (127, 1, 0),
              (0, 0, 1), (255, 0, 1), (170, 85, 0), (128, 128, 1)]
    rng = random.Random(20261130)
    values += [(rng.randrange(256), rng.randrange(256), rng.randrange(2)) for _ in range(16)]
    for index, (a, b, carry) in enumerate(values):
        yield f"add8_{index:02d}", add8(a, b, carry), a + b + carry
