/*
    Barrett reduction with N and mu read from memory, with the trigger pin
    set directly. Used for the CPA on a secret x.

    Differences from simpleserial-barrett-asm:
    - N and mu are not constants. They are read from the modulus struct
      (n at offset 0, mu at offset 4), whose address is in r0.
    - There is no TRIGGER_STAGE. The window always runs from the first
      Barrett instruction to the store of the result.
    - The conditional subtraction uses N in r1 (loaded from memory), not
      the two-step immediate subtraction.

    r0 is free because barrett_window takes no arguments. It is loaded
    before trigger high and nothing in the window writes it.

    r1, r2 and r3 are set to 0 before trigger high. Otherwise they would
    hold leftovers from the caller (r2 held mu), and the first writes in
    the window would flip bits that depend on the run. With 0, every write
    of r1, r2 and r3 in the window has a known old value.
*/

    .syntax unified
    .cpu cortex-m4
    .thumb

// The trigger is pin PA7: writing bit 7 to SODR sets it high, to CODR sets it low
#define PIOA_SODR 0x400E0E30
#define PIOA_CODR 0x400E0E34
#define TRIGGER_PIN 0x80

/*
    void barrett_window(void)
    Reads x from x_in, and N and mu from modulus. Writes x mod N to r_out.
    Clears r1, r2 and r3, then sets the trigger high before the first
    Barrett instruction and low right after the store of the result.
*/
    .text
    .global barrett_window
    .type   barrett_window, %function
    .thumb_func
barrett_window:
    push    {r4, r5, r6, r7, lr}
    ldr     r4, =PIOA_SODR
    ldr     r6, =PIOA_CODR
    movs    r7, #TRIGGER_PIN
    ldr     r5, =x_in
    ldr     r0, =modulus            @ address of modulus
    movs    r1, #0                  @ clear leftovers, so old values are known
    movs    r2, #0
    movs    r3, #0

    str     r7, [r4]                @ trigger high
    ldr     r2, [r5]                @ x = x_in
    ldr     r3, [r0, #4]            @ mu = modulus.mu
    ldr     r5, =r_out              @ address of r_out
    umull   r1, r3, r3, r2          @ q = (x * mu) >> 32, in r3
    ldr     r1, [r0]                @ N = modulus.n
    mls     r2, r1, r3, r2          @ r = x - q * N
    subs    r3, r2, r1              @ t = r - N
    mvns    r3, r3                  @ ~t
    lsrs    r3, r3, #31             @ reduce_flag = (~t) >> 31
    negs    r3, r3                  @ mask = -reduce_flag
    ands    r3, r1                  @ sel = mask & N
    subs    r2, r2, r3              @ r = r - sel
    str     r2, [r5]                @ r_out = r
    str     r7, [r6]                @ trigger low

    pop     {r4, r5, r6, r7, pc}
    .size   barrett_window, . - barrett_window
    .ltorg
