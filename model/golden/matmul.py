"""Scalar INT8 tile. Not generated from RTL."""


def sext_i8(raw: int) -> int:
    raw &= 0xFF
    return raw - 256 if raw >= 128 else raw


def mul_i8(a: int, b: int) -> int:
    return sext_i8(a) * sext_i8(b)


def add_i32(acc: int, prod: int) -> int:
    return (acc + prod) & 0xFFFFFFFF


def tile(a_rows, w_rows, rows: int, cols: int, m: int, n: int, k: int):
    """Physical rows*cols accumulators. Inactive lanes stay 0.

    a_rows[i][t] and w_rows[t][j] are ints, either signed or raw bytes.
    Returns a list of rows of unsigned 32-bit accumulator words.
    """
    out = [[0] * cols for _ in range(rows)]
    for i in range(m):
        for j in range(n):
            acc = 0
            for t in range(k):
                acc = add_i32(acc, mul_i8(a_rows[i][t], w_rows[t][j]))
            out[i][j] = acc
    return out
