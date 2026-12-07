/*
    Board code for the CPA on HQC-1's Barrett reduction.
    The reduction and both trigger edges are in barrett.S.

    The board keeps a secret x. The computer sets it once and then sends
    the modulus N and mu = floor(2^32 / N) on every run.

    'k' and 3 bytes: the secret x (lowest byte first). The board only acknowledges.
    'b' and 6 bytes: N (2 bytes), then mu (4 bytes), lowest byte first.
        The board replies 'r' and 4 bytes: x mod N (lowest byte first).

    The reply is only a lab check. A real attacker never sees it: two
    replies for coprime moduli reveal x by the Chinese remainder theorem.
*/

#include <stdint.h>
#include "hal.h"
#include "simpleserial.h"

// The modulus N and its Barrett constant mu, read by barrett_window in barrett.S.
// The field offsets (n at 0, mu at 4) are fixed by barrett.S.
struct {
    volatile uint32_t n;
    volatile uint32_t mu;
} modulus;

// Read and written by barrett_window in barrett.S.
volatile uint32_t x_in;
volatile uint32_t r_out;

void barrett_window(void);

/*
    Runs when the computer sends 'k'. Stores the secret x for later runs
    of barrett_window.
*/
uint8_t handle_secret(uint8_t *buf, uint8_t len)
{
    x_in = buf[0] | (buf[1] << 8) | (buf[2] << 16);
    return 0;
}

/*
    Runs when the computer sends 'b'. Stores N and mu for barrett_window,
    runs it, and sends x mod N back.
*/
uint8_t handle_barrett(uint8_t *buf, uint8_t len)
{
    modulus.n = buf[0] | (buf[1] << 8);
    modulus.mu = (uint32_t)buf[2] | ((uint32_t)buf[3] << 8) |
                 ((uint32_t)buf[4] << 16) | ((uint32_t)buf[5] << 24);

    barrett_window();

    uint32_t r = r_out;
    buf[0] = r;
    buf[1] = r >> 8;
    buf[2] = r >> 16;
    buf[3] = r >> 24;
    simpleserial_put('r', 4, buf);
    return 0;
}

/*
    Sets up the board and the trigger pin, links the 'k' and 'b' commands
    to their handlers, then waits for commands from the computer forever.
*/
int main(void)
{
    platform_init();
    init_uart();
    trigger_setup();

    simpleserial_init();
    simpleserial_addcmd('k', 3, handle_secret);
    simpleserial_addcmd('b', 6, handle_barrett);

    while (1)
        simpleserial_get();
}
