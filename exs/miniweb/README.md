This folder holds the mini web examples over the generic `lib2`
modules (<a href="../../emu/generic.c" target="_blank" rel="noopener noreferrer">emu/generic.c</a>): a tiny HTTP server that answers Picat
computations, and a UDP echo pair.

## miniweb.pi -- a tiny HTTP server

<a href="miniweb.pi" target="_blank" rel="noopener noreferrer">miniweb.pi</a> serves the N-queens problem over HTTP: `GET
/queens?n=N` answers the board as HTML (solved by the `cp` library)
and `GET /queens?n=N&fmt=json` answers the solution as a JSON object
(`jsonx.pi`).  Other paths answer 404, a non-integer or out-of-range
`n` answers 400, and an `n` with no solution (2, 3) answers "no
solution".

The server shape is one accept loop: `repeat, sock_accept, handle,
fail`, with each connection read until the header block (`\r\n\r\n`)
ends, routed, and answered with `Content-Length` and
`Connection: close`.  The request is parsed with the standard
string built-ins (`split`, `join`, `append` as the prefix test) --
strings are lists of single-character atoms, so a received byte
chunk (int codes) becomes a string with `[chr(C) : C in Bytes]`.

Run from the repo root (the server binds 127.0.0.1, default port
8907):

```sh
PICATPATH=.:./lib2 emu/picat exs/miniweb/miniweb.pi [Port]

curl 'http://127.0.0.1:8907/queens?n=8'             # the HTML board
curl 'http://127.0.0.1:8907/queens?n=8&fmt=json'    # {"solution":[...],"n":8}
curl 'http://127.0.0.1:8907/queens?n=3'             # no solution for N=3
curl 'http://127.0.0.1:8907/nope'                   # 404
```

<a href="../../test/miniweb_check.sh" target="_blank" rel="noopener noreferrer">test/miniweb_check.sh</a> starts the server, exercises these endpoints
over HTTP (including validating that the JSON answer really is a
solution), and runs the UDP echo pair below.

## udp_echo.pi -- a UDP echo pair

<a href="udp_echo.pi" target="_blank" rel="noopener noreferrer">udp_echo.pi</a> runs as a server (echoing each datagram back
upper-cased) or as a client (sending one string and printing the
reply), showing `sock_dgram`, `sock_sendto`/`sock_recvfrom` and the
`ipv4/1` helper:

```sh
PICATPATH=.:./lib2 emu/picat exs/miniweb/udp_echo.pi server 8908 &
PICATPATH=.:./lib2 emu/picat exs/miniweb/udp_echo.pi client 8908 hello world
-> HELLO WORLD
```

## Notes for writing over these modules

* The module declaration must match the file base name, and a file
  WITHOUT a module declaration cannot resolve its `import`s at all in
  this build -- always declare `module <file-name>.`.
* The `sock.pi` constants are 0-arity functions: call them WITH
  parens (`af_inet()`, `sock_stream()`); a bare `af_inet` is the atom.
* `picat -c exs/miniweb/miniweb.pi` (with `PICATPATH` including
  `lib2`) compile-checks the examples without running them.
* `sock_socket/3` writes the fd into its third argument (a
  predicate, not a function returning the fd).
* `to_integer` takes an atom or a number (including a string of
  digits), not a codes list.  `to_string` of an int codes list gives
  the printed text (`[72,69,...]`), so print codes as
  `[chr(C) : C in Cs]`.
* Strings are lists of single-character atoms: parse the request with
  the standard `util.split`/`util.join`, use `append(Prefix, _, S)`
  as the prefix/contains test, `cond(Cond, Then, Else)` as the
  conditional expression, and `to_uppercase`/`strip` from the
  standard modules.  A char literal in a cons pattern must match the
  string's char atoms -- compare with `==` rather than matching a
  quoted literal inside `[...]`.
