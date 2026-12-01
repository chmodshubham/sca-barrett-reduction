/*
    Board code that sends back the register values of the assembly Barrett
    reduction. The reduction and the register saves are in barrett.S.

    The computer sends 'b' and 3 bytes: the number x (lowest byte first).
    The board replies 'r' and 76 bytes: regs[0..18], 4 bytes each, lowest byte first.
*/

#include <stdint.h>
#include "hal.h"
#include "simpleserial.h"

#define N_REGS 19

// Read and written by barrett_regs in barrett.S.
volatile uint32_t x_in;
volatile uint32_t r_out;
volatile uint32_t regs[N_REGS];

void barrett_regs(void);

/*
    Runs when the computer sends 'b'. Stores x for barrett_regs, runs it,
    and sends the saved register values back.
*/
uint8_t handle_barrett(uint8_t *buf, uint8_t len)
{
    x_in = buf[0] | (buf[1] << 8) | (buf[2] << 16);

    barrett_regs();

    uint8_t reply[4 * N_REGS];
    for (int i = 0; i < N_REGS; i++) {
        uint32_t value = regs[i];
        reply[4 * i] = value;
        reply[4 * i + 1] = value >> 8;
        reply[4 * i + 2] = value >> 16;
        reply[4 * i + 3] = value >> 24;
    }
    simpleserial_put('r', sizeof(reply), reply);
    return 0;
}

/*
    Sets up the board, links the 'b' command to handle_barrett,
    then waits for commands from the computer forever.
*/
int main(void)
{
    platform_init();
    init_uart();
    trigger_setup();

    simpleserial_init();
    simpleserial_addcmd('b', 3, handle_barrett);

    while (1)
        simpleserial_get();
}
