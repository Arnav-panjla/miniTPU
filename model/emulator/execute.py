"""Functional instruction execution with initialized-byte checking."""
from sw.assembler.encode import disassemble, validate_program, IsaError, BASELINE
from model.golden.matmul import sext_i8, add_i32
from model.golden.vec import as_i32, requant


def execute(program, memory, *, multiplier=1, shift=5):
    validate_program(program)
    if not 0 <= multiplier < 1 << 31 or not 0 <= shift <= 62:
        raise IsaError('requant configuration')
    regions = [bytearray(BASELINE['scalars'][name]) for name in ('cap_a','cap_w','cap_acc','cap_o')]
    valid = [bytearray(len(r)) for r in regions]

    def read(r, addr, count):
        if addr < 0 or addr+count > len(regions[r]) or not all(valid[r][addr:addr+count]):
            raise IsaError('uninitialized or out-of-range read')
        return regions[r][addr:addr+count]

    def write(r, addr, data):
        if addr < 0 or addr+len(data) > len(regions[r]):
            raise IsaError('out-of-range write')
        regions[r][addr:addr+len(data)] = data
        valid[r][addr:addr+len(data)] = bytes([1])*len(data)

    def word(addr):
        return int.from_bytes(read(2,addr,4),'little')

    for pc, blob in enumerate(program):
        f = disassemble(blob)
        op,m,n,k = f['opcode'],f['m'],f['n'],f['k']
        if op == 'HALT':
            if pc != len(program)-1: raise IsaError('early HALT')
            return memory
        if op == 'SYNC': continue
        if op in ('LOAD','STORE'):
            r,ext,local,count = (f[x] for x in ('region','ext','local','nbytes'))
            if not count or (ext|local|count)&7 or ext+count>len(memory): raise IsaError('DMA range or alignment')
            if op == 'LOAD': write(r,local,memory[ext:ext+count])
            else: memory[ext:ext+count] = read(r,local,count)
            continue
        if not 1 <= m <= 8 or not 1 <= n <= 8: raise IsaError('dimensions')
        if op in ('MATMUL','MATMUL_ACC'):
            if not 1 <= k <= 256 or f['acc_off']%4: raise IsaError('GEMM fields')
            for i in range(m):
                for j in range(n):
                    address=f['acc_off']+4*(i*n+j)
                    acc=word(address) if op=='MATMUL_ACC' else 0
                    for p in range(k):
                        acc=add_i32(acc,sext_i8(read(0,f['a_off']+i*k+p,1)[0])*sext_i8(read(1,f['w_off']+p*n+j,1)[0]))
                    write(2,address,acc.to_bytes(4,'little'))
        else:
            if f['acc_off']%4: raise IsaError('ACC alignment')
            for index in range(m*n):
                address=f['acc_off']+index*4
                acc=word(address)
                if op=='ADD_BIAS':
                    if f['w_off']%4: raise IsaError('bias alignment')
                    acc=add_i32(acc,int.from_bytes(read(1,f['w_off']+(index%n)*4,4),'little'))
                elif op=='RELU': acc=max(0,as_i32(acc))
                elif op=='REQUANT':
                    write(3,f['o_off']+index,bytes([requant(acc,multiplier,shift)&255]));continue
                else: raise IsaError('opcode')
                write(2,address,acc.to_bytes(4,'little'))
    raise IsaError('HALT')
