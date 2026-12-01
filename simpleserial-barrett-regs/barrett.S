/*
    The Barrett instructions of ../simpleserial-barrett-asm/barrett.S, with a
    store after each one that saves the register it wrote into regs[].

    The extra stores change the timing, so this code is only for reading the
    register values, never for power traces. The Barrett instructions must
    stay the same as in ../simpleserial-barrett-asm/barrett.S;
    register_values.ipynb checks this.
    r4 (address of regs) and r6 (scratch) are not used by the Barrett code.
*/

    .syntax unified
    .cpu cortex-m4
    .thumb

// Copied from HQC v5.1.0, src/ref/hqc-1/parameters.h
#define PARAM_N 17669
#define PARAM_N_MU 243079

#if PARAM_N_MU != 4294967296 / PARAM_N
#error "PARAM_N_MU must be floor(2^32 / PARAM_N)"
#endif

/*
    void barrett_regs(void)
    Reads x from x_in, writes x mod PARAM_N to r_out, and fills regs[0..18]:
    0-2 r1, r2, r3 on entry; 3-16 the register written by each instruction
    from ldr r2 to the last subs, in order (umull writes two); 17-18 r_out
    before and after the store. ldr r5, =x_in is not saved.
*/
    .text
    .global barrett_regs
    .type   barrett_regs, %function
    .thumb_func
barrett_regs:
    push    {r4, r5, r6, lr}
    ldr     r4, =regs
    str     r1, [r4, #0]
    str     r2, [r4, #4]
    str     r3, [r4, #8]
    ldr     r5, =x_in

    ldr     r2, [r5]                @ x = x_in
    str     r2, [r4, #12]
    ldr     r3, =PARAM_N_MU         @ mu
    str     r3, [r4, #16]
    ldr     r5, =r_out              @ address of r_out
    str     r5, [r4, #20]
    umull   r1, r3, r3, r2          @ q = (x * mu) >> 32, in r3
    str     r1, [r4, #24]
    str     r3, [r4, #28]
    movw    r1, #PARAM_N            @ N
    str     r1, [r4, #32]
    mls     r2, r1, r3, r2          @ r = x - q * N
    str     r2, [r4, #36]
    sub.w   r3, r2, #(PARAM_N - 5)  @ t = r - N, first step
    str     r3, [r4, #40]
    subs    r3, #5                  @ t = r - N, second step
    str     r3, [r4, #44]
    mvns    r3, r3                  @ ~t
    str     r3, [r4, #48]
    lsrs    r3, r3, #31             @ reduce_flag = (~t) >> 31
    str     r3, [r4, #52]
    negs    r3, r3                  @ mask = -reduce_flag
    str     r3, [r4, #56]
    ands    r3, r1                  @ sel = mask & N
    str     r3, [r4, #60]
    subs    r2, r2, r3              @ r = r - sel
    str     r2, [r4, #64]
    ldr     r6, [r5]
    str     r6, [r4, #68]
    str     r2, [r5]                @ r_out = r
    ldr     r6, [r5]
    str     r6, [r4, #72]

    pop     {r4, r5, r6, pc}
    .size   barrett_regs, . - barrett_regs
    .ltorg
