import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

@cocotb.test()
async def all_products(d):
    cocotb.start_soon(Clock(d.clk,10,unit='ns').start())
    d.rst_n.value=0
    d.step.value=0
    d.clear.value=0
    d.a_v.value=d.b_v.value=0
    d.a_i.value=d.b_i.value=0
    async def tick():
        await RisingEdge(d.clk)
        await Timer(1,unit='ns')
    await tick()
    d.rst_n.value=1
    d.step.value=1
    d.a_v.value=d.b_v.value=1
    acc=0
    for a in range(-128,128):
        for b in range(-128,128):
            d.a_i.value=a&255
            d.b_i.value=b&255
            await tick()
            acc=(acc+a*b)&0xffffffff
            assert int(d.acc.value)==acc,(a,b)
            assert int(d.a_o.value)==a&255
            assert int(d.b_o.value)==b&255
    d.step.value=0
    d.clear.value=1
    await tick()
    assert int(d.acc.value)==int(d.a_vo.value)==int(d.b_vo.value)==0
    d.clear.value=0
    await tick()
    assert int(d.acc.value)==0
