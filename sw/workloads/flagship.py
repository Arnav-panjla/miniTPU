"""Deterministic tiled workload with dedicated eight-byte DMA staging buffers."""
from sw.assembler.encode import (encode_load, encode_store, encode_matmul,
    encode_matmul_acc, encode_add_bias, encode_relu, encode_requant,
    encode_sync, encode_halt, validate_program)
from model.golden.vec import requant


def build_workload():
    a = [[((i * 13 + p * 7) % 17) - 8 for p in range(259)] for i in range(13)]
    w = [[((p * 3 + j * 11) % 19) - 9 for j in range(11)] for p in range(259)]
    bias = [j * 37 - 180 for j in range(11)]
    memory = bytearray([0xA5]) * (1 << 20)
    program, outputs = [], []
    cursor = 0x1000

    def stage(data, pad=0x5A):
        nonlocal cursor
        count = (len(data) + 7) & ~7
        address = cursor
        memory[address:address + count] = data + bytes([pad]) * (count - len(data))
        cursor += count + 16
        return address, count

    for row in (0, 8):
        for col in (0, 8):
            m, n = min(8, 13-row), min(8, 11-col)
            acc_init, acc_size = stage(bytes(4*m*n), pad=0)
            program.append(encode_load(2,acc_init,0,acc_size))
            for start, k in ((0, 256), (256, 3)):
                aa = bytes(a[i][p] & 255 for i in range(row,row+m) for p in range(start,start+k))
                ww = bytes(w[p][j] & 255 for p in range(start,start+k) for j in range(col,col+n))
                for region, payload in ((0, aa), (1, ww)):
                    ext, size = stage(payload)
                    program.append(encode_load(region, ext, 0, size))
                encode = encode_matmul if start == 0 else encode_matmul_acc
                program.append(encode(m,n,k,rows=8,cols=8))
            raw_ext, raw_nbytes = stage(bytes(4*m*n))
            program.append(encode_store(2,raw_ext,0,raw_nbytes))
            ext, size = stage(b''.join((b & 0xffffffff).to_bytes(4,'little') for b in bias[col:col+n]))
            program.append(encode_load(1,ext,0,size))
            program.append(encode_add_bias(m,n,0,0,rows=8,cols=8))
            program.append(encode_relu(m,n,0,rows=8,cols=8))
            ext, size = stage(bytes(m*n))
            program.append(encode_load(3,ext,0,size))
            program.append(encode_requant(m,n,0,0,rows=8,cols=8))
            program.append(encode_store(3,ext,0,size))
            outputs.append(dict(ext=ext,m=m,n=n,row=row,col=col,nbytes=size,raw_ext=raw_ext,raw_nbytes=raw_nbytes))
    program += [encode_sync(), encode_halt()]
    validate_program(program)
    raw = [[sum(a[i][p]*w[p][j] for p in range(259)) & 0xffffffff for j in range(11)] for i in range(13)]
    expected = [[requant(max(0,sum(a[i][p]*w[p][j] for p in range(259))+bias[j]),1,5) for j in range(11)] for i in range(13)]
    return dict(program=program,memory=memory,outputs=outputs,a=a,w=w,bias=bias,
                multiplier=1,shift=5,raw_expected=raw,expected=expected)


def gather_output(memory, workload):
    out = [[0]*11 for _ in range(13)]
    for tile in workload['outputs']:
        for i in range(tile['m']):
            for j in range(tile['n']):
                value = memory[tile['ext']+i*tile['n']+j]
                out[tile['row']+i][tile['col']+j] = value-256 if value >=128 else value
    return out
