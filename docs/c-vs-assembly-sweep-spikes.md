# Why the C Trigger Sweep Changes the Power Measurements, but the Assembly Sweep Doesn't

## 1. What are we trying to understand?

The experiment moves the **trigger-low point** through the code and then compares power measurements.

The goal is to see where power leakage occurs while the processor executes the Barrett reduction.

The important difference is:

- **C sweep:** lowering the trigger uses a function call (`trigger_low()`).
- **Assembly sweep:** lowering the trigger uses one assembly instruction (`str r7, [r6]`).

These may lower the same physical pin, but they do not have the same effect on the processor.

## 2. First, what does the trigger do?

A trigger is a signal that helps the measurement device line up its power recording with the microcontroller's execution.

In this experiment, the trigger pin is PA7:

- **Trigger high** establishes the start/reference of the capture.
- **Trigger low** marks a point in the code that the researchers move from test to test.

Moving trigger low does **not** stop the power recording. The Husky records its fixed capture from trigger high. The researchers move the trigger-low point to study how it lines up with the code and the power trace.

## 3. Why the C version is not just a simple pin change

### Diagram: what the C trigger call actually does

```mermaid
flowchart TD
    A[Barrett code is running] --> B[Call trigger_low]
    B --> C[Save registers]
    C --> D[Call helper functions]
    D --> E[Calculate pin/register information]
    E --> F[GPIO pin goes LOW]
    F --> G[Return from function]
    G --> H[Restore saved registers]
    H --> I[More pin-configuration work]
    I --> J[Barrett code continues]
```

The pin goes low at **F**, partway through the function. Work happens both before and after that transition.

### Image: the C call next to the assembly store

![Timeline of the code around the trigger-low point in the C and assembly sweeps](./img/sweep-trigger-timeline.png)

In the C sweep, about 20 cycles of the call run before the pin goes low and about 100 cycles run after it, so the Barrett code after trigger low waits about 120 cycles. In the assembly sweep, one store lowers the pin and the Barrett code continues right after it.

In the C firmware, the code calls:

```c
trigger_low();
```

It looks as though this should simply lower the pin. But a function call requires the processor to do more work.

Simplified, the call involves:

1. Jumping into the function.
2. Saving registers that must be preserved.
3. Calling other helper functions.
4. Calculating or handling the pin/register information.
5. Actually lowering the pin.
6. Returning from the function.
7. Restoring saved registers.
8. Running additional pin-configuration code.

**The physical pin goes low in the middle of this work, not at the start or end of the function.**

The trigger function therefore adds processor activity both before and after the trigger-low transition.

The document's measurements estimate that the function's overall activity delays the Barrett instructions after the trigger call by roughly **120 cycles**.

## 4. How can the C trigger call itself change the power trace?

### Diagram: the trigger function adds its own activity

```mermaid
flowchart TD
    A[Input-dependent value is in r4] --> B[push saves r4 to memory]
    B --> C[GPIO pin goes LOW]
    C --> D[Function returns]
    D --> E[Saved value is restored into r4]
    E --> F[Extra pin configuration]
    B -. value may affect power .-> G[Possible power spike before trigger-low]
    E -. restored value may affect power .-> H[Possible power spike after trigger-low]
```

The same save/restore instructions can handle different values. That is one reason the function can add power differences of its own.

The function's extra instructions can produce power activity of their own. Some of that activity can depend on values the processor is currently handling.

### A. Saving a register can create a spike before trigger low

A **register** is a small, fast storage location inside the processor, such as `r4`.

While Barrett reduction is being executed, `r4` may hold an intermediate value—such as `x`, `q`, `t`, or another value.

When the trigger function is called, the compiler may save `r4` so the function does not destroy a value that the Barrett code needs later. In this experiment, the function saves registers with an instruction such as:

```asm
push {r4, lr}
```

This writes the contents of `r4` to memory.

The instruction is the same, but the **value being written** can vary from one input to another. Writing different values can produce different electrical activity and therefore a detectable difference in the power measurements.

That is why spikes can appear before the trigger-low line in the C sweep.

The reported spike is roughly 15–18 cycles before the line, depending on the test. The spike moves when the trigger-low point moves because it is associated with the work performed inside the trigger call.

**These spikes may be caused by the trigger function's register-saving work, rather than by the Barrett instruction the experiment was meant to examine.**

### Image: a spike from the trigger call in a real C test

![Welch t-test of C sweep test 7](../figures/trigger-sweep/test7_halves.png)

C sweep test 7, where `r4` holds `t` when `trigger_low()` saves it. The sharp spike at about cycle 118, just before the trigger-low line at cycle 134, comes from the trigger call. The spike at about cycle 151, after the line, comes from the restore and save that follow.

### B. Restoring registers can create spikes after trigger low

The function does not end as soon as the pin goes low.

After the transition, it returns and restores saved registers. For example, it may load the saved value back into `r4`.

If the restored value depends on the input, that memory read/register update can also create distinguishable power activity.

The function also performs further pin-configuration work after the transition.

Consequently, the C sweep can show additional spikes after trigger low, too.

Not every test shows the same spikes: whether a saved/restored value varies between the input groups affects whether a statistical difference is visible.

## 5. The C trigger call also delays the Barrett code

### Diagram: the call creates a gap in execution

```mermaid
flowchart LR
    A[Barrett instruction A] --> B[Barrett instruction B]
    B --> C[trigger_low function]
    C --> D[Many extra instructions ~120 cycles]
    D --> E[Barrett instruction C]
    E --> F[Barrett instruction D]
```

Instructions after the function call must wait until the function returns. This shifts their timing.

The trigger function takes time to execute.

When it is inserted into the Barrett code, instructions that come after the call cannot execute until the function returns.

The document estimates that this can shift subsequent Barrett activity by about **120 cycles**.

For example, an instruction that normally appears around cycle 107 may appear around cycle 228 in a test where the trigger call has been inserted at that point.

This is another reason the C plots can look different from test to test: the trigger function changes the timing of the code being measured.

### Image: Barrett code pushed behind the trigger call

![Welch t-test of C sweep test 11](../figures/trigger-sweep/test11_halves.png)

C sweep test 11, where the trigger call sits right after reading `x`. The large multiply peak no longer appears near cycle 105, where it is in test 1. It appears at about cycle 232, after the call has finished.

The capture is only about 250 cycles long (1000 samples, with 4 samples per cycle), so this delay can also push some activity close to the end of the recorded window.

## 6. The compiler can change the Barrett instructions, too

Adding a function call changes what the compiler has to arrange.

Values may need to survive across the call, so the compiler may:

- use different registers;
- save different registers;
- move calculations before or after the call; or
- choose different instructions.

The document gives examples where instructions change between tests. In one case, an operation that was a single multiply-subtract (`mls`) is split into a multiplication (`muls`) and a subtraction (`subs`).

That can introduce power activity from an intermediate operation that did not exist in the original compiled code.

So the C sweep can change **both**:

- the activity and leakage caused by the trigger function itself; and
- the machine code and timing of the Barrett computation around it.

This makes the C sweep harder to interpret as a clean way to locate leakage.

## 7. Why the assembly trigger is different

### Diagram: the assembly trigger is a single store

```mermaid
flowchart TD
    A[r7 contains constant 0x80] --> C[str r7, r6]
    B[r6 contains fixed GPIO address] --> C
    C --> D[GPIO pin goes LOW]
```

Unlike the C function, this path does not call helpers or save/restore registers. The trigger registers are prepared before the capture reference and hold fixed trigger-related values.

In the assembly sweep, the trigger-low operation is written directly as one instruction:

```asm
str r7, [r6]
```

Here:

- `r7` holds the constant trigger bit (`0x80`).
- `r6` holds the fixed address of the GPIO clear register.
- `str` writes the value in `r7` to the address in `r6`.

This store causes the pin to go low.

Unlike the C function call, this single instruction does not need to call helper functions, save registers to the stack, restore them, or run the extra pin-configuration sequence.

The registers used for the trigger are prepared before trigger high and do not hold values derived from the input `x`.

The store writes the same constant (`0x80`) to the same fixed address each time.

**The assembly trigger is therefore designed to avoid introducing input-dependent activity from the trigger mechanism itself.**

It still takes a small amount of processor time, but the document reports only about a 1–2-cycle shift for the code after the store, rather than the roughly 120-cycle delay associated with the C function.

## 8. Why the assembly plots look the same

### Diagram: same instructions, trigger line moves

```mermaid
flowchart TD
    A[Same fixed Barrett instructions] --> B[Same execution timing and leakage pattern]
    B --> C[Move trigger-low store between tests]
    C --> D[The reference line crosses different parts of the pattern]
```

The capture continues for its fixed duration. Moving the trigger-low point does not erase the later power measurements.

The assembly sweep changes the position of the trigger-low store, but the Barrett instructions are manually written and remain the same across tests.

So:

- the same instructions execute;
- they use the same registers;
- their timing stays nearly the same;
- the leakage pattern stays in the same places.

The researchers move the trigger-low line across this fixed pattern.

As the line moves earlier, fewer leakage peaks fall before it. But the power trace itself does not move or disappear—the capture continues from trigger high for its fixed duration.

This is why the assembly plots look almost identical, while the trigger line changes position.

### Image: two real assembly tests

![Welch t-test of assembly sweep test 1](../figures/asm-sweep/test1_halves.png)

![Welch t-test of assembly sweep test 11](../figures/asm-sweep/test11_halves.png)

Assembly sweep test 1 (trigger low after the last instruction, at cycle 21) and test 11 (trigger low after `umull`, at cycle 9). The peaks are in the same places in both plots. Only the trigger-low line has moved.

## 9. C sweep vs. Assembly sweep

|                                                         | C sweep                                | Assembly sweep                                            |
| ------------------------------------------------------- | -------------------------------------- | --------------------------------------------------------- |
| How trigger low is produced                             | `trigger_low()` function call          | One `str r7, [r6]` instruction                            |
| Extra work around pin transition                        | Many instructions and helper functions | Minimal                                                   |
| Register saving/restoring                               | Can occur                              | No trigger-related save/restore                           |
| Trigger mechanism can introduce data-dependent activity | Yes, for values saved/restored         | Designed to avoid this; uses fixed trigger values/address |
| Delay to Barrett code after trigger call/store          | Roughly 120 cycles                     | Roughly 1–2 cycles                                        |
| Compiler changes Barrett code between tests             | Can happen                             | Barrett instructions are manually written and fixed       |
| Power/leakage plots                                     | Can vary from test to test             | Pattern remains nearly fixed; only trigger line moves     |

### Image: every test of both sweeps

![Leaking cycles and trigger-low point of every test in the C and assembly sweeps](./img/sweep-leak-map.png)

Each row is one test, each dot a leaking cycle, and the orange mark the trigger-low point. In the C sweep, the leaks just before the line move with it, and tests 8 to 11 gain new leaks near the end of the capture, where the delayed Barrett code runs. In the assembly sweep, the leaks stay in the same columns in every test while the line moves.

## 10. The main takeaway

**The C sweep can change the power measurements because the trigger is a function call that does extra work.** That extra work can save or restore input-dependent values, produce its own power spikes, delay the Barrett code, and cause the compiler to rearrange or change instructions.

**The assembly sweep uses a single store to lower the trigger pin.** It writes a constant to a fixed address and avoids the function-call overhead. The Barrett instructions remain the same, so the leakage pattern stays fixed while the trigger-low line is moved.

In short:

> **The C sweep changes more than the trigger's position—it can change the processor's activity and the code being executed. The assembly sweep is much closer to moving only the timing reference, which makes the leakage easier to interpret.**
