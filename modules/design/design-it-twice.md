# Design it twice (optional fork exploration)

Use this pattern only when an architectural choice is hard to reverse and has no obviously superior option. Skip it whenever one clean approach clearly fits.

## Steps

1. **Frame constraints once.** Write 5–8 lines listing the real codebase constraints, callers, and invariants every candidate must satisfy.
2. **Spawn 2–3 parallel read-only subagents** in one message, each with a fresh context and a contrasting design constraint:
   - **Candidate A:** minimize the public interface (1–3 entry points, deep module hiding internals).
   - **Candidate B:** optimize for the most common caller and simplest test setup.
   - **Candidate C (optional):** isolate external I/O behind explicit adapters for parallel or cross-repo seams.
3. **Ask each candidate for the same 4 items:** interface signatures and error modes, caller usage snippet, what stays hidden behind the seam, and where tradeoffs hurt.
4. **Pick a base and graft.** Score candidates on interface depth, single-owner state, blast radius, and testability. Pick the cleanest base, then graft the 1–2 strongest ideas from losing candidates by hand under one coherent mental model. If candidates converge on one shape, ship consensus with no graft. If they wildly diverge, tighten the framing and re-run instead of averaging. Confirm with the user before writing units.
