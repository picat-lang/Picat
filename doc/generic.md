# Generic building blocks — the FFI, sockets, processes, and the `lib2` modules

The native binary of the `experimental` branch carries a small generic
primitive layer, <a href="../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a> (compiled with `-DGENERIC`), with
Picat modules over it in `lib2/`:

- **`so.pi`** — the dynamic-library foreign-function interface (FFI);
- **`sock.pi`** — integer-fd sockets with a readiness wait;
- **`proc.pi`** — child processes over pipes;
- **`timex.pi`** — clocks (monotonic and wall);
- the **pure-Picat** modules `bits.pi`, `jsonx.pi` (JSON parse/emit),
  `csvx.pi`, `logx.pi`, `testx.pi` (a small test framework).

**The module-by-module API reference is <a href="../lib2/README.md" target="_blank" rel="noopener noreferrer">lib2/README.md</a>:**
<a href="../lib2/README.md" target="_blank" rel="noopener noreferrer">lib2/README.md</a>. Complete examples: the tiny HTTP
server and UDP echo pair in
<a href="../exs/miniweb/README.md" target="_blank" rel="noopener noreferrer">exs/miniweb/README.md</a>, and an OpenGL demo
over the FFI in <a href="../exs/opengl/README.md" target="_blank" rel="noopener noreferrer">exs/opengl/README.md</a>.
This page is the guide: what the layer is, how to call it, the
marshalling language, and the quirks that shape real programs.

## Definitions

- **FFI** — foreign-function interface: loading a shared library
  (`.so`) at runtime and calling its C functions from Picat.
- **marshalling** — converting Picat values into C call arguments and
  results. The FFI's marshalling is driven by a small **type
  language**.
- **integer fd** — a socket or pipe as the same integer file descriptor
  the OS uses, so any fd (a subprocess pipe, a TUN device) is
  interchangeable with a socket.
- **pure-Picat module** — needs no C support: works on every build,
  including the browser/wasm build.
- **native-only module** — needs <a href="../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a> in the binary: works
  on the native build only, not on wasm.

## The FFI (`so.pi`)

Any shared library can be loaded at runtime and its functions called
through the marshalling type language. The calls:

| call | meaning |
|---|---|
| `so_open(Soname, H)` | load the library (dlopen; the soname is resolved by the loader, e.g. `libc.so.6`) |
| `so_sym(H, Name, Ptr)` | look up a symbol (dlsym); `Ptr` is the function pointer as an integer |
| `so_call(Ret, Ptr, Args, R)` | call it: `Ret` is the return-value atom — `void`, `double`, or anything else (integer/pointer) — `Args` the marshalled argument list, `R` the return value |
| `so_close(H)` | unload |

The marshalling type language (one lowercase letter per argument,
inside `$`-structures):

| type | C type | Picat value |
|---|---|---|
| `i` | `long` | an integer |
| `u` | `unsigned long` | an integer |
| `p` | a pointer as an integer | an integer |
| `s` | `char*` (one C arg, NUL-terminated) | a string (list of chars) or an atom |
| `b` | `char*` (same as `s`; conventionally used for binary buffers) | a string or a bytes buffer |
| `d` | `double` | a number |

Both `s` and `b` marshal **one** C argument (the byte pointer); the
length is passed explicitly as a separate `i` argument when the C
function needs it — exactly what the SHA-256 example does.

A real example — the SHA-256 of `"abc"` with libcrypto (verified:
prints the well-known `ba7816bf...` digest):

```picat
import so.
main =>
    so_open("libcrypto.so", H),
    so_sym(H, "SHA256", Ptr),
    buf_alloc(32, Out),
    so_call(ptr, Ptr, [$b("abc"), $i(3), $p(Out), $i(32)], _),
    buf_peek(Out, 32, Digest),
    buf_free(Out),
    so_close(H),
    foreach (B in Digest) printf("%02x", B) end, nl.
```

The byte-buffer primitives (`buf_alloc(N, P)`, `buf_poke(P, Bytes)`,
`buf_peek(P, N, Bytes)`, `buf_free(P)`) round out the FFI; reading a
NUL-terminated C string out of a buffer is a few lines of Picat on top
of `buf_peek` (the OpenGL demo in
<a href="../exs/opengl/gltri.pi" target="_blank" rel="noopener noreferrer">exs/opengl/gltri.pi</a> defines such a helper).

### FFI quirks that shape real programs

- **At most 12 arguments per call** (`GENERIC_MAX_ARGS`); an
  all-double call (`d` types only) caps at **3** arguments — a C
  function like `glClearColor` (4 doubles) is unusable through the
  FFI; draw the equivalent as geometry instead.
- **`d()` is a C `double`.** A C function taking `float` (32-bit)
  parameters is unusable — the bit patterns differ. Use the integer
  entry points of a library where possible.
- **A `$`-structure does not evaluate plain arithmetic in its
  arguments**: `$i(W*H*3)` builds the unevaluated term
  `i(256*256*3)` and the FFI rejects it. Precompute into a variable
  first (`Sz = W*H*3`, then `$i(Sz)`). Dot notations (e.g.
  `$i(Hdr.length)`) *are* evaluated inside `$`-structures.
- **0-arity Picat functions need parentheses** in `$i(...)`: a bare
  `gl_triangles` is just an atom, which the `i()` marshalling rejects;
  write `gl_triangles()`.
- The return-value atom is `void` for C `void` functions, `double`
  for C doubles, and anything else (by convention `int`/`ptr`) for
  integer/pointer returns.

## Networking (`sock.pi`)

Sockets as integer file descriptors, with a readiness wait:

```picat
import sock.
main =>
    sock_socket(af_inet(), sock_dgram(), Ufd),
    sock_bind(Ufd, ipv4("0.0.0.0"), 8907),
    repeat,
        sock_recvfrom(Ufd, 4096, Data, Addr, Port, _),
        sock_sendto(Ufd, Data, Addr, Port, _),
        fail.                       % a UDP echo server
```

- `sock_socket(af_inet(), sock_dgram()|sock_stream(), Fd)` — create;
  `af_inet()`/`af_inet6()` are the 0-arity domain constants;
- `sock_bind(Fd, ipv4("0.0.0.0"), Port)` — bind to an address/port;
- `sock_recvfrom`/`sock_sendto` — UDP; `sock_listen`/`sock_accept` —
  TCP; `sock_connect` — outgoing streams;
- `sock_select(ReadFds, TimeoutMs, Ready)` — wait for readability with
  a timeout: the event-loop primitive for servers that own several
  fds;
- because fds are plain integers, a subprocess pipe fd (from
  `proc.pi`) or any other fd is interchangeable with a socket.

The complete tiny HTTP server (`GET /queens?n=N` answers the board as
HTML or the solution as JSON) and the UDP echo pair are in
<a href="../exs/miniweb/README.md" target="_blank" rel="noopener noreferrer">exs/miniweb/</a>, with the check script
<a href="../test/miniweb_check.sh" target="_blank" rel="noopener noreferrer">test/miniweb_check.sh</a>.

## Child processes (`proc.pi`), clocks (`timex.pi`), keys (`key.pi`)

- `proc.pi` — spawn a child with its stdin/stdout wired to pipes;
  read/write the fds; wait for the exit status. The pipe fds compose
  with `sock_select`.
- `timex.pi` — `mono_ms(Ms)` (the monotonic clock, milliseconds, never
  goes back — the one for timers and durations) and `now_ms(Ms)` (the
  wall clock, milliseconds since the epoch), plus the easy sleep:
  `sleep_ms(Ms)` and `usleep(Us)` (wall clock).
- `key.pi` — terminal key input: `key_raw(1)` puts stdin in cbreak
  mode (no line buffering, no echo, enter delivers 13, esc 27; FAILS
  on a non-tty stdin), `key_raw(0)` restores. `key_wait(Key)` blocks
  until one key is readable (Key = the key code; arrow keys deliver
  an escape sequence of several bytes — drain with a loop).
  `key_ready(TimeoutMs, Key, Ready)` waits up to a timeout. The easy
  pattern:

  ```picat
  import key.
  main =>
      key_raw(1),
      println("press enter or esc"),
      key_wait(K),
      key_raw(0),
      (K == 13 -> println("enter") ; println("esc or other")).
  ```

## The pure-Picat modules

Work on every build, including the browser/wasm build:

- **`bits.pi`** — bit buffers: `bits_new(N) = Buf`, `bits_len(Buf) =
  NBits`, `put_bits(Buf, Pos, V, NBits, Pos1)`, `get_bits(Buf, Pos,
  NBits, V, Pos1)`, `put_byte(Buf, Pos, V)`, `get_byte(Buf, Pos, V)`,
  and the pure-arithmetic alignment helper
  `align_pos(Pos, Align, Pos1)`;
- **`jsonx.pi`** — JSON parse (`json_parse(Text) = Term`) and emit
  (`json_emit(Term) = Text`), with whitespace tolerance and the
  number forms (`1e3`, `1.5e-3`, ...);
- **`csvx.pi`** — CSV parse (`csv_parse(Text) = Rows`) and emit
  (`csv_emit(Rows) = Text`) with quoting rules;
- **`logx.pi`** — leveled logging with one-line format:
  `log_info(Msg)`, `log_warn(Msg)`, `log_error(Msg)`;
- **`testx.pi`** — a small test framework: `test_start(Name)`,
  `test_ok(Cond, Label)`, `test_eq(Got, Want, Label)`,
  `test_summary`.

## Requirements and the wasm split

- The native-only modules (`so`, `sock`, `proc`, `timex`) need the
  tree's binary (built with `-DGENERIC`); run with `PICATPATH`
  including `lib2`.
- The pure-Picat modules (`bits`, `jsonx`, `csvx`, `logx`, `testx`)
  work on any build, including wasm — see
  <a href="webasm.md" target="_blank" rel="noopener noreferrer">webasm.md</a> for the wasm preloading.
- `test/generic_check.sh [--native DIR] [--wasm]` validates the whole
  layer: the FFI over libcrypto, UDP echo through `sock_select`,
  spawn/wait over pipes, JSON/CSV round trips, and the pure-Picat
  modules under the wasm build.

## A nontrivial example over the FFI

<a href="../exs/opengl/README.md" target="_blank" rel="noopener noreferrer">exs/opengl/</a> renders a gradient triangle
with full desktop OpenGL (GLX) called through the FFI and writes a
PPM image — the guide there documents every FFI quirk the demo hit
(integer NDC vertices, `GL_QUADS` vs `GL_TRIANGLES`, the 3-double
cap, the `$`-structure arithmetic rule).
