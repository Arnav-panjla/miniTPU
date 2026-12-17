import random
from sw.assembler.encode import encode_matmul, IsaError
rng = random.Random(7919)
for case in range(10000):
    m,n,k = rng.randint(0,9),rng.randint(0,9),rng.randint(0,258)
    a,w,c = (rng.choice([-1,0,1,32767,32768,65535,rng.randrange(33000)]), rng.randrange(33000),rng.randrange(17000))
    valid = 1<=m<=8 and 1<=n<=8 and 1<=k<=256 and 0<=a and a+m*k<=32768 and w+k*n<=32768 and c%4==0 and c+4*m*n<=16384
    try: blob=encode_matmul(m,n,k,a,w,c,rows=8,cols=8)
    except IsaError: assert not valid,(case,m,n,k,a,w,c)
    else: assert valid and len(blob)==16,(case,m,n,k,a,w,c)
print('PASS 10000 independent boundary-biased encoder cases, seed 7919')
