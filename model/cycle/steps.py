def enabled_steps(k: int, r: int, c: int) -> int:
    """Enabled compute steps for a physical array.

    ponytail: stalls, DMA, and vector issue are not in this count.
    Add them in the cycle model when a trace exists to calibrate against.
    """
    if k < 1 or r < 1 or c < 1:
        raise ValueError("k, r, c must be >= 1")
    return k + r + c - 2
