"""Vector post-process golden reference. Not generated from RTL."""


def as_i32(word: int) -> int:
    word &= 0xFFFFFFFF
    return word - (1 << 32) if word >= (1 << 31) else word


def as_u32(signed: int) -> int:
    return signed & 0xFFFFFFFF


def add_bias(acc_words, bias_words, m: int, n: int):
    out = []
    for i in range(m):
        for j in range(n):
            acc = as_i32(acc_words[i * n + j])
            bias = as_i32(bias_words[j])
            out.append(as_u32(acc + bias))
    return out


def relu(acc_words):
    out = []
    for w in acc_words:
        v = as_i32(w)
        out.append(as_u32(v if v > 0 else 0))
    return out


def requant(word, multiplier: int, shift: int) -> int:
    x = as_i32(word)
    product = x * multiplier
    if shift == 0:
        q = product
    else:
        bias = 1 << (shift - 1)
        mag = abs(product)
        rounded = (mag + bias) >> shift
        q = rounded if product >= 0 else -rounded
    if q > 127:
        return 127
    if q < -128:
        return -128
    return q


def _check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def _run_self_check():
    _check(as_i32(0xFFFFFFFF) == -1, "as_i32 all-ones")
    _check(as_i32(0x80000000) == -(1 << 31), "as_i32 min")
    _check(as_u32(2**31 - 1) == 2**31 - 1, "as_u32 max")
    _check(as_u32(-1) == 0xFFFFFFFF, "as_u32 wrap")

    wrapped_hi = add_bias([0x7FFFFFFF], [1], 1, 1)[0]
    _check(wrapped_hi == 0x80000000, "INT32 wrap past 2**31-1")
    wrapped_lo = add_bias([0x80000000], [0xFFFFFFFF], 1, 1)[0]
    _check(wrapped_lo == 0x7FFFFFFF, "INT32 wrap below -2**31")

    _check(relu([0xFFFFFFFF])[0] == 0, "relu -1")
    _check(relu([0])[0] == 0, "relu 0")
    _check(relu([1])[0] == 1, "relu 1")
    _check(relu([0x80000000])[0] == 0, "relu -2**31")

    # Requant ties: |product| = 2**(shift-1) mod 2**shift → half-away-from-zero at shift 1 and 2.
    _check(requant(1, 1, 1) == 1, "requant tie shift1 +")
    _check(requant(0xFFFFFFFF, 1, 1) == -1, "requant tie shift1 -")
    _check(requant(2, 1, 2) == 1, "requant tie shift2 +")
    _check(requant(0xFFFFFFFE, 1, 2) == -1, "requant tie shift2 -")

    _check(requant(100, 0, 0) == 0, "multiplier 0")
    _check(requant(1, 2**31 - 1, 0) == 127, "multiplier max shift 0 saturates")

    _check(requant(64, 1, 0) == 64, "shift 0 no round")
    _check(requant(4, 1, 1) == 2, "shift 1")
    _check(requant(0x60000000, 2, 31) == 2, "shift 31")
    _check(requant(0x7FFFFFFF, 2**31 - 1, 62) == 1, "shift 62")

    _check(requant(0x7FFFFFFF, 2**31 - 1, 0) == 127, "saturate high")
    _check(requant(0x80000000, 2**31 - 1, 0) == -128, "saturate low")


if __name__ == "__main__":
    _run_self_check()
    print("vec golden self-check ok")