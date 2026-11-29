# Index of new calls

One alphabetical index of every call the `experimental` branch adds on
top of `main` — the lookup the guides above do not give. Each entry:
the call, its module, a one-line meaning, and where it is documented
(all links open in a new window): the **guide** (a page in this folder
or an example-folder README) and the **source** (the `.pi` file, whose
header comment shows the calling conventions).

Modules and their sources: `parblock`, `parblock_pvm`,
`parblock_pvm_dyn`, `par`, `thread`, `pp`, `pb`, `satext`, `udf`,
`fp`, `so`, `sock`, `proc`, `timex`, `bits`, `jsonx`, `csvx`, `logx`,
`testx` in <a href="../lib2/" target="_blank" rel="noopener noreferrer">lib2/</a>; `global_reif`, `global_reif_graph` in `lib2/` and `lib/`;
the `bp.*` entries are C-level builtins of the interpreter (no source
module — documented in the guides and the example-folder READMEs).

| call | module | meaning | documented in |
|---|---|---|---|
| `acquire_mutex(M)` | `thread` | lock a mutex | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `af_inet()` / `af_inet6()` | `sock` | the 0-arity address-domain constants (2 / 10) | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `align_pos(Pos, Align, Pos1)` | `bits` | the pure-arithmetic alignment helper | [guide](generic.md) · <a href="../lib2/bits.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `bp.c_satext_last_status(St)` | builtin | how the last `solve` resolved: 1 SAT / 2 UNSAT / 0 unknown-or-abandoned | [guide](satext.md) · [examples](../exs/satext/) |
| `bp.c_satext_set_solver(Spec)` | builtin | select the external SAT solver / portfolio from code | [guide](satext.md) · [examples](../exs/satext/) |
| `bp.pvm_claim(Max, V)` | builtin | atomically claim the next value of a session's `1..Max` work set | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_chunk(Lo, Hi)` | builtin | bind the caller's statically assigned value range | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_collect(R)` | builtin | end the session: kill sweep, reaps, copy-out; R = 1 or the list of all reported terms | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_delegate(On)` | builtin | open/close the delegation window for nested solves | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_fork(NT, Mode, C)` | builtin | arm a PVM session (modes 1/2/3) | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_fork_lb(NT, ...)` | builtin | the band-lifting mode-2 fork (backpack B&B) | [builtin reference](../exs/parallel/README.md) |
| `bp.pvm_fork_rw(NT, M)` | builtin | first-wins mode 2 (race M candidates up front) | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_report(T)` | builtin | report a solution (any ground term) by value / append a result | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_solution(S)` | builtin | root side: bind S to the reported solution term | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_wait_marker` | builtin | wait for a solution's completion marker before the kill sweep | <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `bp.pvm_worker_id(I)` | builtin | bind the caller's worker id (0 in the root) | [guide](parblock.md) · <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">builtin reference</a> |
| `buf_alloc(N, Ptr)` | `so` | allocate a zeroed byte buffer | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `buf_free(Ptr)` | `so` | free a byte buffer | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `buf_poke(Ptr, Bytes)` | `so` | write bytes into a buffer | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `buf_peek(Ptr, Len, Bytes)` | `so` | read bytes out of a buffer | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `callv(F, X) = Y` | `fp` | apply a function value (the apply bridge) | [guide](fp.md) · <a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `collect(H) = V` | `parblock` | the detached task's value, or the rethrown exception, exactly once | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `collect(F, From, To, P) = L` | `fp` | comprehension replacement in a lambda body | [guide](fp.md) · <a href="../exs/fp/README.md" target="_blank" rel="noopener noreferrer">fp README</a> |
| `comp(F, G, X) = F(G(X))` | `fp` | compose two function-terms | [guide](fp.md) · <a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `compose(Fs, X) = Y` | `fp` | n-ary composition, right-to-left | [guide](fp.md) · <a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `counter_get(C) = V` | `thread` | read a shared counter | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `csv_emit(Rows) = Text` | `csvx` | emit a whole CSV file | [guide](generic.md) · <a href="../lib2/csvx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `csv_emit_row(Fields) = Text` | `csvx` | emit one CSV row | [guide](generic.md) · <a href="../lib2/csvx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `csv_parse(Text) = Rows` | `csvx` | parse a whole CSV file (RFC 4180 quoting) | [guide](generic.md) · <a href="../lib2/csvx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `csv_parse_row(Text) = Fields` | `csvx` | parse one CSV row | [guide](generic.md) · <a href="../lib2/csvx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `circuit_reif(Args, B)` / `circuit_test(Args, B)` | `global_reif_graph` | reified `circuit` | [guide](reified_globals.md) · <a href="../lib2/global_reif_graph.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `count_all_solve(Opts, Vars) = C` | `cp2` / `sat2` | `count_all(solve(Opts, Vars))` with the zero-slice trap handled in one place | [guide](udf.md) · <a href="../lib2/cp2.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `detach0(F) = H` / `detach1(F, A) = H` | `parblock` | run a task detached; the handle collects its value once | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `effect0(F)` / `effect1(F, A)` | `parblock` | run AT MOST ONCE per key, even across backtracking | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `filterf(P, L) = L2` | `fp` | filter for function values (P is applied as an expression) | [guide](fp.md) · <a href="../exs/fp/README.md" target="_blank" rel="noopener noreferrer">fp README</a> |
| `get_bits(Buf, Pos, NBits, V, Pos1)` | `bits` | read NBits at Pos (MSB-first, index from 0) | [guide](generic.md) · <a href="../lib2/bits.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `get_byte(Buf, Pos, V)` | `bits` | read one byte | [guide](generic.md) · <a href="../lib2/bits.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `ipv4(Str) = Addr` | `sock` | dotted-quad string to a binary address | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `join(T)` | `thread` | wait for a thread | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `json_emit(Value) = Text` | `jsonx` | emit JSON | [guide](generic.md) · <a href="../lib2/jsonx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `json_parse(Text) = Value` | `jsonx` | parse JSON (objects to maps, arrays to lists) | [guide](generic.md) · <a href="../lib2/jsonx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `log_error(Msg)` / `log_info(Msg)` / `log_warn(Msg)` | `logx` | one `level time message` line each | [guide](generic.md) · <a href="../lib2/logx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `map_par(F, Xs) = Ys` | `parblock` | ordered parallel map | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `map_par(NT, F, Xs) = Ys` | `parblock_pvm` | the same over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `map_race(Fs, Xs) = Ys` | `parblock` | per element, the first F in Fs to terminate with a value wins | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `map_race(NT, Fs, Xs) = Ys` | `parblock_pvm` | the same over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `mono_ms(Ms)` | `timex` | the monotonic clock (never goes back) | [guide](generic.md) · <a href="../lib2/timex.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `new_counter() = C` | `thread` | a shared counter | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `new_mutex() = M` | `thread` | a mutex | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `new_sem(N) = S` | `thread` | a counting semaphore | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `new_thread(Task, Args) = T` | `thread` | start a real-OS thread | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `now_ms(Ms)` | `timex` | the wall clock, ms since the epoch | [guide](generic.md) · <a href="../lib2/timex.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_all(P, Xs)` | `parblock` | fail-fast predicate check over all elements | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_all(NT, P, Xs)` | `parblock_pvm` | the same over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_any(P, Xs)` | `parblock` | first X with P(X) | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_any(NT, P, Xs)` | `parblock_pvm` | the same over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_begin(NT)` | `parblock_pvm` | open a task-parallel block session | [guide](parblock.md) (block forms) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_cl(I, F)` / `par_cl(I, F, A)` | `parblock_pvm` | register the task `F()` / `F(A)` under the written index `I` (the block form of `par_run`) | [guide](parblock.md) (block forms) · <a href="../exs/parallel/parblock/README.md" target="_blank" rel="noopener noreferrer">parblock README</a> · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_end(Rs)` | `parblock_pvm` | end the block: serial registration walk, then the mode-2 split; results in task order | [guide](parblock.md) (block forms) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_fib_fast(N) = R` | `par` | the parallel fast-doubling fib array | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_max(X) = M` / `par_min(X) = M` | `par` | parallel reductions | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_prod(X) = P` | `par` | parallel product | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_run(Tasks) = Rs` | `parblock` | all tasks run, results in task order; a task exception aborts the whole par | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_run(NT, Tasks) = Rs` | `parblock_pvm` | the fixed-chunk split over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_run_dyn(NT, Tasks) = Rs` | `parblock_pvm_dyn` | the dynamic shared-cursor backend (uneven task costs) | [guide](parblock.md) · <a href="../lib2/parblock_pvm_dyn.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_scale(X, S) = R` | `par` | elementwise map | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_scan(X) = R` | `par` | parallel prefix scan | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `par_sum(X) = S` | `par` | parallel sum | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `p_sem(S)` / `v_sem(S)` | `thread` | semaphore P/V | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `pfib(N) = R` / `pfib_at(N) = F` | `pp` | the functional front end over `par` | [guide](parblock.md) · <a href="../lib2/pp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `pipe(Fs, X) = Y` | `fp` | n-ary pipeline, left-to-right | [guide](fp.md) · <a href="../lib2/fp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `proc_kill(Pid, Sig)` | `proc` | signal a child | [guide](generic.md) · <a href="../lib2/proc.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `proc_spawn(Cmd, Argv, Pid, InFd, OutFd)` | `proc` | start a child; the parent gets its stdin/stdout fds | [guide](generic.md) · <a href="../lib2/proc.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `proc_wait(Pid, Rc)` | `proc` | wait for a child, return the exit code | [guide](generic.md) · <a href="../lib2/proc.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `psum(X) = S` / `pprod(X) = P` / `pmin(X) = M` / `pmax(X) = M` / `pscan(X) = R` / `pscale(X, S) = R` | `pp` | the functional data-parallel front end | [guide](parblock.md) · <a href="../lib2/pp.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `peek_cstr(Ptr) = Str` | `so` | read a NUL-terminated C string | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `peek_le(Ptr, N) = V` | `so` | read an N-byte little-endian word | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `put_bits(Buf, Pos, V, NBits, Pos1)` | `bits` | write NBits at Pos (MSB-first, index from 0) | [guide](generic.md) · <a href="../lib2/bits.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `put_byte(Buf, Pos, V)` | `bits` | write one byte | [guide](generic.md) · <a href="../lib2/bits.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race(F, Xs) = (W, Y)` | `parblock` | the first X in written order whose F(X) terminates with a value wins | [guide](parblock.md) · <a href="../lib2/parblock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race(NT, F, Xs)` | `parblock_pvm` | the portfolio over fork()-ed workers | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race_begin(NT)` | `parblock_pvm` | open a portfolio-race block session (NT = 0: pool-1, the serial written-order contract) | [guide](parblock.md) (block forms) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race_cl(I, F)` / `race_cl(I, F, A)` | `parblock_pvm` | one clause of the block body; F() / F(A) must complete with a GROUND value; a candidate that throws or fails drops out | [guide](parblock.md) (block forms) · <a href="../exs/parallel/parblock/README.md" target="_blank" rel="noopener noreferrer">parblock README</a> · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race_end(R)` | `parblock_pvm` | R = [won, I, V]: the winning clause and its by-value value; all dropped out → `$parblock_raceb_empty` | [guide](parblock.md) (block forms) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `race_res(NT, F, Xs) = S` | `parblock_pvm` | the first-wins portfolio; S = [won, W, Y] | [guide](parblock.md) · <a href="../lib2/parblock_pvm.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `release_mutex(M)` | `thread` | unlock a mutex | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `result(T) = R` | `thread` | read a thread's result after join | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `selfapply(F, X[,Y[,Z]]) = ...` | `fp` | anonymous recursion: the lambda takes itself as its first parameter | [guide](fp.md) · <a href="../exs/fp/README.md" target="_blank" rel="noopener noreferrer">fp README</a> |
| `so_call(Ret, Ptr, Args, R)` | `so` | call a C function through the marshalling type language | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `so_close(H)` | `so` | unload a shared library | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `so_open(Soname, H)` | `so` | load a shared library (dlopen) | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `so_sym(H, Name, Ptr)` | `so` | look up a symbol (dlsym) | [guide](generic.md) · <a href="../lib2/so.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_accept(Fd, ClientFd)` | `sock` | accept a TCP connection | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_bind(Fd, Addr, Port)` | `sock` | bind to an address/port | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_close(Fd)` | `sock` | close a socket | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_connect(Fd, Addr, Port)` | `sock` | connect an outgoing stream | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_listen(Fd, Backlog)` | `sock` | listen for TCP connections | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_nonblock(Fd)` | `sock` | set non-blocking mode | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_recv(Fd, Max, Bytes, Recvd)` / `sock_send(Fd, Bytes, Sent)` | `sock` | move bytes on a connected stream | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_recvfrom(Fd, Max, Data, Addr, Port, N)` / `sock_sendto(Fd, Bytes, Addr, Port, N)` | `sock` | UDP datagrams | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_select(ReadFds, TimeoutMs, Ready)` | `sock` | wait for readability with a timeout (the event-loop primitive) | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_setopt_int(Fd, Level, Opt, Val)` | `sock` | set a socket option | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `sock_socket(Domain, Type, Fd)` | `sock` | create a socket (integer fd) | [guide](generic.md) · <a href="../lib2/sock.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `start(T)` | `thread` | run a thread | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `test_eq(Got, Want, Label)` | `testx` | assert equality, tally pass/fail | [guide](generic.md) · <a href="../lib2/testx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `test_ok(Cond, Label)` | `testx` | assert a condition, tally pass/fail | [guide](generic.md) · <a href="../lib2/testx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `test_start(Name)` | `testx` | start a test case | [guide](generic.md) · <a href="../lib2/testx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `test_summary` | `testx` | print the tally; halt 1 on any failure | [guide](generic.md) · <a href="../lib2/testx.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `this_thread() = T` | `thread` | the caller's thread id | [guide](parblock.md) · <a href="../lib2/thread.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `truth(Goal) = B` | `fp` | the expression-to-goal bridge (any goal as a true/false expression) | [guide](fp.md) · <a href="../exs/fp/README.md" target="_blank" rel="noopener noreferrer">fp README</a> |
| `udf.define(Head, Body)` | `udf` | register a user function for use inside constraints | [guide](udf.md) · <a href="../lib2/udf.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `udf.evaluate(Term)` | `udf` | evaluate a `$`-quoted udf call outside a constraint | [guide](udf.md) · <a href="../lib2/udf.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `wall_ms() = T` | `par` | the wall clock (ms) | [guide](parblock.md) · <a href="../lib2/par.pi" target="_blank" rel="noopener noreferrer">source</a> |
| `write_dimacs(File, Clauses)` | `satext` | write a DIMACS CNF file | [guide](satext.md) · <a href="../lib2/satext.pi" target="_blank" rel="noopener noreferrer">source</a> |

## The solver-facing modules (constraint stores, not call tables)

- **`pb`** — the pseudo-Boolean store: `pb.new(NVars)`, `pb.card(B, Rel, K, Idx)`, `pb.lin(B, Rel, K, Terms)`, `pb.solve_store(B)`, `pb.solve_res(B)`, `pb.to_opb()`, and the `#`-syntax flow (`X :: 0..1` declarations, `pb.reset()`, `pb.add_vars(K)`, `pb.declare(V, Domain)`, `pb.declare_bool(V)`) — [guide](pb.md) · <a href="../exs/pb/README.md" target="_blank" rel="noopener noreferrer">pb README</a> · <a href="../lib2/pb.pi" target="_blank" rel="noopener noreferrer">source</a>
- **`satext`** — `satext.solve(Spec, Clauses, Status, Model)` (Spec is an argv list; Status is the atom `sat`/`unsat`/`unknown`), `satext.cnf_info(Clauses, NVars, NClauses, NLits)` — [guide](satext.md)
- **`fp`** — the lambda value `$lambda([X1,...,Xk], Body)` and its body language — [guide](fp.md) · <a href="../exs/fp/README.md" target="_blank" rel="noopener noreferrer">fp README</a>
- **`udf`** — the constraint operators (`#=`, `#>=`, ... redefined by the per-solver operator files) and `$apply`/`$call` inside constraints — [guide](udf.md)
- **`global_reif` / `global_reif_graph`** — the reified global constraints: for each constraint `g` the pair `g_reif(Args, B)` / `g_test(Args, B)` (`all_different`, `all_distinct`, `all_different_except_0`, `increasing(_strict)`, `decreasing(_strict)`, `lex_le`, `lex_lt`, `scalar_product`, `element`, `element0`, `table_in`, `table_notin`, `count`, `global_cardinality`, `assignment`, `neqs`, `notin`, `matrix_element`, `regular`, and `circuit`/`subcircuit` in `global_reif_graph`) — [guide](reified_globals.md)

## Notes

- The `parblock` block forms (`race_begin`/`race_cl`/`race_end`,
  `par_begin`/`par_cl`/`par_end`) have their own section in
  [parblock.md](parblock.md).
- The `bp.pvm_*` builtin reference table (session arming, modes,
  report-by-value semantics, the completion-marker protocol) is in
  <a href="../exs/parallel/README.md" target="_blank" rel="noopener noreferrer">exs/parallel/README.md</a>.
- The `lib2` module headers show each module's calls and a worked
  example (`head -20 FILE` shows the calling conventions).
