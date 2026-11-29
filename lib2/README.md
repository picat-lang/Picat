The `lib2` directory holds the Picat runtime library modules that the
interpreter loads through `PICATPATH`, plus the modules this project
adds on top of them.

The added modules fall into two groups.

The first group is low-level building blocks backed by the C
primitives of <a href="../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a>.  They are compiled into the standard
`picat` binary.  The webassembly build under <a href="../webasm" target="_blank" rel="noopener noreferrer">webasm/</a> does not
compile that file, so these modules are native-only: do not import
them from code that runs there.

- <a href="so.pi" target="_blank" rel="noopener noreferrer">so.pi</a> -- the dynamic-library interface: `so_open(Path, Handle)`
  loads a shared library, `so_sym(Handle, Name, Ptr)` looks up a
  symbol, `so_call(Ret, Ptr, Args, Res)` calls it with a small
  marshalling type language for `Args`/`Ret` (the module header
  documents the type codes), and `so_close(Handle)` unloads it.
  Byte buffers for pointer arguments: `buf_alloc(N, Ptr)`,
  `buf_poke(Ptr, Bytes)`, `buf_peek(Ptr, Len, Bytes)`,
  `buf_free(Ptr)`.
- <a href="sock.pi" target="_blank" rel="noopener noreferrer">sock.pi</a> -- sockets as integer file descriptors, the same form the
  operating system uses, so a subprocess pipe or a TUN device fd is
  interchangeable with a socket.  Create with `sock_socket(Domain,
  Type, Fd)`; wire up with `sock_connect`, `sock_bind`, `sock_listen`,
  `sock_accept`; move bytes with `sock_send`, `sock_recv`,
  `sock_sendto`, `sock_recvfrom`; tune with `sock_setopt_int`,
  `sock_nonblock`; wait for readability with a timeout via
  `sock_select(ReadFds, TimeoutMs, Ready)`.  `ipv4(Str) = Addr`
  converts a dotted-quad string.  The `sock_` prefix avoids the
  built-in `select/3` that Picat 4.0 ships.
- <a href="proc.pi" target="_blank" rel="noopener noreferrer">proc.pi</a> -- child processes: `proc_spawn(Cmd, Argv, Pid, InFd,
  OutFd)` starts a program and gives the parent the ends of its
  stdin/stdout as fds, `proc_wait(Pid, Rc)` waits and returns the
  exit code, `proc_kill(Pid, Sig)` signals it.
- <a href="timex.pi" target="_blank" rel="noopener noreferrer">timex.pi</a> -- clocks: `now_ms(Ms)` (wall clock, milliseconds since
  the epoch) and `mono_ms(Ms)` (a monotonic clock for timeouts).

The second group is plain Picat with no C dependency; it also runs in
the webassembly build:

- <a href="bits.pi" target="_blank" rel="noopener noreferrer">bits.pi</a> -- bit-level reads and writes over byte arrays:
  `bits_new(N) = Buf`, `put_bits(Buf, Pos, V, NBits, Pos1)`,
  `get_bits(Buf, Pos, NBits, V, Pos1)`, `align_pos(Pos, Align, Pos1)`,
  `bits_len(Buf) = NBits`, plus the byte helpers `put_byte`/`get_byte`.
  Bit indices start at 0, MSB-first within each byte; the caller owns
  the position.
- <a href="jsonx.pi" target="_blank" rel="noopener noreferrer">jsonx.pi</a> -- JSON parsing and emission: `json_parse(Text) = Value`
  (objects to maps, arrays to lists, strings/numbers/booleans/null to
  their natural forms) and `json_emit(Value) = Text` (the inverse).
  Malformed input throws `json_parse_error(...)`.
- <a href="csvx.pi" target="_blank" rel="noopener noreferrer">csvx.pi</a> -- CSV parsing and emission: `csv_parse(Text) = Rows`
  (a whole file as a list of rows, each row a list of field strings),
  `csv_parse_row(Text) = Fields` (one row), and the inverses
  `csv_emit(Rows) = Text`, `csv_emit_row(Fields) = Text`.  Quoted
  fields with embedded commas, quotes and newlines follow RFC 4180.
- <a href="testx.pi" target="_blank" rel="noopener noreferrer">testx.pi</a> -- a minimal assert-based test convention:
  `test_start(Name)`, `test_ok(Cond, Label)`, `test_eq(Got, Want,
  Label)` tally pass/fail in a global map, and `test_summary` prints
  the tally and halts with status 1 on any failure.
- <a href="logx.pi" target="_blank" rel="noopener noreferrer">logx.pi</a> -- timestamped logging: `log_info(Msg)`, `log_warn(Msg)`,
  `log_error(Msg)` each print one `level time message` line to
  standard output.  It builds on <a href="timex.pi" target="_blank" rel="noopener noreferrer">timex.pi</a>, so it is native-only in
  practice despite being pure Picat itself.

Each module starts with a header comment that shows its calls and a
worked example, so `head -20 FILE` shows the calling conventions
without reading the implementation.  They are ordinary `.pi`
sources found through `PICATPATH`, compiled on demand by the loader
like the modules that came with the distribution.

<a href="../test/generic_check.sh" target="_blank" rel="noopener noreferrer">test/generic_check.sh</a> compiles all of them and runs functional
cases over the FFI, clocks, bit buffers, JSON, CSV, UDP+select and
subprocess spawning.  See the repository root <a href="README.md" target="_blank" rel="noopener noreferrer">README.md</a> for how to
build the interpreter with these modules.
