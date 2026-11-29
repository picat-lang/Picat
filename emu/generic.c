/*
 * generic.c -- the generic primitive layer (native only; the webasm
 * build excludes this file and the Picat modules over it).
 *
 * A small set of ORTHOGONAL, generic constructs -- no application logic:
 *
 *   G1  dynamic-library interface: so_open/2, so_sym/3, so_call/4,
 *       so_close/1 (dlopen/dlsym/call/dlclose with a small marshalling
 *       type language), plus explicit byte buffers: buf_alloc/2,
 *       buf_free/1, buf_peek/3, buf_poke/2.
 *   G5  time: now_ms/1 (wall, epoch ms), mono_ms/1 (monotonic),
 *       sleep_us/1 (nanosleep; the Picat wrappers give sleep_ms/usleep).
 *   G2  integer-fd sockets + one readiness primitive: sock_socket/3,
 *       sock_bind/3, sock_listen/2, sock_accept/2, sock_connect/3,
 *       sock_send/3, sock_recv/4, sock_sendto/5, sock_recvfrom/5,
 *       sock_setopt_int/4, sock_nonblock/1, sock_close/1, select/3.
 *   G4  process control: proc_spawn/5, proc_wait/2, proc_kill/2.
 *   G6  terminal key input: tty_raw/1 (cbreak mode on stdin),
 *       key_wait/1 (blocking one-byte read), key_ready/3 (read with
 *       a timeout).
 *
 * Everything fails loud: BP_FALSE on any OS-level error (the Picat
 * wrappers over these throw structured exceptions naming the
 * operation).  Bytes are Picat lists of integer codes 0-255 or atoms /
 * strings (text); text conversion uses pp_str_to_c_str.
 *
 * All the primitives registered here are collected in Cboot_generic(),
 * called from cpreds.c's Cboot under #ifdef GENERIC (the native build
 * passes -DGENERIC; the webasm build does not).
 */

#include "bprolog.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <dlfcn.h>
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/select.h>
#include <termios.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>

#define GENERIC_MAX_ARGS 12

/* does the struct term e have the functor name/arity? */
static int generic_functor_is(BPLONG e, const char *name, int arity)
{
    SYM_REC_PTR sym;
    DEREF(e);
    if (!ISSTRUCT(e)) return 0;
    sym = GET_STR_SYM_REC(e);
    return GET_ARITY(sym) == arity && strcmp(GET_NAME(sym), name) == 0;
}

/* ---------------------------------------------------------------- */
/* helpers                                                           */

/* a Picat byte list (integer codes 0-255, or a string of chars) or
   atom -> a malloc'd C buffer; *out_len gets the byte count (NUL not
   counted, not added) */
static int generic_byte_val(BPLONG h, unsigned char *out)
{
    DEREF(h);
    if (ISINT(h)) {
        long v = INTVAL(h);
        if (v < 0 || v > 255) return -1;
        *out = (unsigned char)v;
        return 0;
    }
    if (ISATOM(h)) {
        SYM_REC_PTR sym = (SYM_REC_PTR)GET_ATM_SYM_REC(h);
        if (GET_ARITY(sym) == 0 && GET_LENGTH(sym) == 1) {
            *out = (unsigned char)GET_NAME(sym)[0];
            return 0;
        }
    }
    return -1;
}

static char *generic_bytes_from_term(BPLONG t, long *out_len)
{
    char *buf;
    long cap = 256, len = 0;
    BPLONG x;

    buf = (char *)malloc(cap);
    if (buf == NULL) return NULL;
    x = t;
    DEREF(x);
    if (ISATOM(x)) {
        /* text: convert via pp_str_to_c_str (NUL-terminated) */
        char tmp[65536];
        if (pp_str_to_c_str(x, tmp, sizeof(tmp)) == BP_ERROR) { free(buf); return NULL; }
        *out_len = (long)strlen(tmp);
        return (char *)strdup(tmp);
    }
    if (ISNIL(x)) { *out_len = 0; return buf; }
    while (ISLIST(x)) {
        BPLONG h = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(x));
        unsigned char v;
        if (generic_byte_val(h, &v) != 0) { free(buf); return NULL; }
        if (len + 1 >= cap) {
            cap *= 2;
            buf = (char *)realloc(buf, cap);
            if (buf == NULL) return NULL;
        }
        buf[len++] = (char)v;
        x = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(x) + 1);
        DEREF(x);
    }
    if (!ISNIL(x)) { free(buf); return NULL; }
    *out_len = len;
    return buf;
}

/* a C buffer -> a Picat list of integer codes */
static BPLONG generic_bytes_to_list(const char *buf, long len)
{
    BPLONG cell, first;
    long i;

    if (len <= 0) return nil_sym;
    first = bp_build_list();
    cell = first;
    for (i = 0; i < len; i++) {
        unify(bp_get_car(cell), bp_build_integer((unsigned char)buf[i]));
        if (i + 1 < len) {
            BPLONG next = bp_build_list();
            unify(bp_get_cdr(cell), next);
            cell = next;
        } else {
            unify(bp_get_cdr(cell), nil_sym);
        }
    }
    return first;
}

/* an address term: a list of 4 ints (IPv4) or 16 ints (IPv6) */
static int generic_addr_from_term(BPLONG t, struct sockaddr_storage *ss, int *sslen)
{
    char buf[64];
    long len = 0;
    char *b = generic_bytes_from_term(t, &len);
    if (b == NULL) return -1;
    if (len == 4) {
        struct sockaddr_in *a = (struct sockaddr_in *)ss;
        memset(a, 0, sizeof(*a));
        a->sin_family = AF_INET;
        memcpy(&a->sin_addr, b, 4);
        *sslen = sizeof(*a);
    } else if (len == 16) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)ss;
        memset(a, 0, sizeof(*a));
        a->sin6_family = AF_INET6;
        memcpy(&a->sin6_addr, b, 16);
        *sslen = sizeof(*a);
    } else {
        free(b); return -1;
    }
    free(b);
    (void)buf;
    return 0;
}

static BPLONG generic_addr_to_list(const struct sockaddr *sa)
{
    if (sa->sa_family == AF_INET) {
        const struct sockaddr_in *a = (const struct sockaddr_in *)sa;
        return generic_bytes_to_list((const char *)&a->sin_addr, 4);
    }
    if (sa->sa_family == AF_INET6) {
        const struct sockaddr_in6 *a = (const struct sockaddr_in6 *)sa;
        return generic_bytes_to_list((const char *)&a->sin6_addr, 16);
    }
    return bp_build_list();
}

static int generic_port_of(const struct sockaddr *sa)
{
    if (sa->sa_family == AF_INET)
        return ntohs(((const struct sockaddr_in *)sa)->sin_port);
    if (sa->sa_family == AF_INET6)
        return ntohs(((const struct sockaddr_in6 *)sa)->sin6_port);
    return 0;
}

/* ---------------------------------------------------------------- */
/* G1: the dynamic-library interface                                 */

int c_so_open(void)
{
    BPLONG Path = ARG(1, 2), Handle = ARG(2, 2);
    char path[4096];
    void *h;
    BPLONG t = Path;

    DEREF(t);
    if (pp_str_to_c_str(t, path, sizeof(path)) == BP_ERROR) return BP_FALSE;
    h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (h == NULL) return BP_FALSE;
    return unify(Handle, bp_build_integer((BPLONG)(long)h));
}

int c_so_sym(void)
{
    BPLONG Handle = ARG(1, 3), Name = ARG(2, 3), P = ARG(3, 3);
    char name[1024];
    void *h, *sym;
    BPLONG t = Name;

    DEREF(Handle);
    if (!ISINT(Handle)) return BP_FALSE;
    h = (void *)(long)INTVAL(Handle);
    DEREF(t);
    if (pp_str_to_c_str(t, name, sizeof(name)) == BP_ERROR) return BP_FALSE;
    sym = dlsym(h, name);
    if (sym == NULL) return BP_FALSE;
    return unify(P, bp_build_integer((BPLONG)(long)sym));
}

int c_so_close(void)
{
    BPLONG Handle = ARG(1, 1);
    void *h;

    DEREF(Handle);
    if (!ISINT(Handle)) return BP_FALSE;
    h = (void *)(long)INTVAL(Handle);
    return (dlclose(h) == 0) ? BP_TRUE : BP_FALSE;
}

/* so_call(Ret, Ptr, Args, Res): Ret in {void,int,ptr,double}; Args is a
   list of i(N)/u(N)/p(P) (marshalled as unsigned long), s(Text)/b(Bytes)
   (a malloc'd byte buffer pointer), d(D) (all-double calls only). */
int c_so_call(void)
{
    BPLONG Ret = ARG(1, 4), Ptr = ARG(2, 4), Args = ARG(3, 4), Res = ARG(4, 4);
    unsigned long a[GENERIC_MAX_ARGS];
    double da[GENERIC_MAX_ARGS];
    char *tmps[GENERIC_MAX_ARGS];
    int isd[GENERIC_MAX_ARGS];
    int n = 0, i, nd = 0;
    BPLONG lst, t = Ret;
    void *f;
    unsigned long r;
    double rd;
    SYM_REC_PTR functor;

    DEREF(Ptr);
    if (!ISINT(Ptr)) return BP_FALSE;
    f = (void *)(long)INTVAL(Ptr);
    if (f == NULL) return BP_FALSE;

    DEREF(t);
    if (!ISATOM(t)) return BP_FALSE;
    functor = GET_ATM_SYM_REC(t);

    lst = Args;
    DEREF(lst);
    while (ISLIST(lst)) {
        BPLONG e = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst));
        if (n > GENERIC_MAX_ARGS) return BP_FALSE;
        tmps[n] = NULL; isd[n] = 0;
        if (generic_functor_is(e, "i", 1) || generic_functor_is(e, "u", 1) ||
            generic_functor_is(e, "p", 1)) {
            BPLONG v = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(e) + 1);
            DEREF(v);
            if (!ISINT(v)) return BP_FALSE;
            a[n] = (unsigned long)INTVAL(v);
        } else if (generic_functor_is(e, "s", 1) || generic_functor_is(e, "b", 1)) {
            BPLONG v = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(e) + 1);
            long len;
            tmps[n] = generic_bytes_from_term(v, &len);
            if (tmps[n] == NULL) return BP_FALSE;
            a[n] = (unsigned long)(long)tmps[n];
        } else if (generic_functor_is(e, "d", 1)) {
            BPLONG v = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(e) + 1);
            DEREF(v);
            if (ISINT(v)) da[n] = (double)INTVAL(v);
            else if (ISFLOAT(v)) da[n] = floatval(v);
            else return BP_FALSE;
            isd[n] = 1; nd++;
        } else {
            return BP_FALSE;
        }
        n++;
        lst = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst) + 1);
        DEREF(lst);
    }
    if (!ISNIL(lst)) return BP_FALSE;

    if (nd == 0) {
        switch (n) {
        case 0: r = (unsigned long)(long)((long (*)(void))f)(); break;
        case 1: r = (unsigned long)(long)((long (*)(unsigned long))f)(a[0]); break;
        case 2: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long))f)(a[0], a[1]); break;
        case 3: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2]); break;
        case 4: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3]); break;
        case 5: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4]); break;
        case 6: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5]); break;
        case 7: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6]); break;
        case 8: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]); break;
        case 9: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]); break;
        case 10: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9]); break;
        case 11: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]); break;
        case 12: r = (unsigned long)(long)((long (*)(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11]); break;
        default: return BP_FALSE;
        }
        rd = 0.0;
    } else if (nd == n) {   /* all-double calls only */
        switch (n) {
        case 1: rd = ((double (*)(double))f)(da[0]); break;
        case 2: rd = ((double (*)(double, double))f)(da[0], da[1]); break;
        case 3: rd = ((double (*)(double, double, double))f)(da[0], da[1], da[2]); break;
        default: return BP_FALSE;
        }
        r = 0;
    } else {
        return BP_FALSE;    /* mixed int/double calls are not supported */
    }

    for (i = 0; i < n; i++) if (tmps[i] != NULL) free(tmps[i]);

    if (strcmp(GET_NAME(functor), "void") == 0)
        return unify(Res, ADDTAG(insert_sym("true", 4, 0), ATM));
    if (strcmp(GET_NAME(functor), "double") == 0)
        return unify(Res, bp_build_float(rd));
    /* int / ptr */
    return unify(Res, bp_build_integer((BPLONG)r));
}

/* ---------------------------------------------------------------- */
/* explicit byte buffers                                             */

int c_buf_alloc(void)
{
    BPLONG N = ARG(1, 2), P = ARG(2, 2);
    void *b;
    BPLONG t = N;

    DEREF(t);
    if (!ISINT(t) || INTVAL(t) < 0) return BP_FALSE;
    b = calloc(1, (size_t)INTVAL(t) + 1);
    if (b == NULL) return BP_FALSE;
    return unify(P, bp_build_integer((BPLONG)(long)b));
}

int c_buf_free(void)
{
    BPLONG P = ARG(1, 1);

    DEREF(P);
    if (!ISINT(P)) return BP_FALSE;
    free((void *)(long)INTVAL(P));
    return BP_TRUE;
}

int c_buf_peek(void)
{
    BPLONG P = ARG(1, 3), Len = ARG(2, 3), Bytes = ARG(3, 3);
    const char *b;

    DEREF(P);
    DEREF(Len);
    if (!ISINT(P) || !ISINT(Len)) return BP_FALSE;
    b = (const char *)(long)INTVAL(P);
    return unify(Bytes, generic_bytes_to_list(b, INTVAL(Len)));
}

int c_buf_poke(void)
{
    BPLONG P = ARG(1, 2), Bytes = ARG(2, 2);
    char *b;
    long len;

    DEREF(P);
    if (!ISINT(P)) return BP_FALSE;
    b = generic_bytes_from_term(Bytes, &len);
    if (b == NULL) return BP_FALSE;
    memcpy((void *)(long)INTVAL(P), b, (size_t)len);
    free(b);
    return BP_TRUE;
}

/* ---------------------------------------------------------------- */
/* G5: time                                                          */

int c_now_ms(void)
{
    BPLONG Ms = ARG(1, 1);
    struct timespec ts;

    clock_gettime(CLOCK_REALTIME, &ts);
    return unify(Ms, bp_build_integer(ts.tv_sec * 1000L + ts.tv_nsec / 1000000L));
}

int c_mono_ms(void)
{
    BPLONG Ms = ARG(1, 1);
    struct timespec ts;

    clock_gettime(CLOCK_MONOTONIC, &ts);
    return unify(Ms, bp_build_integer(ts.tv_sec * 1000L + ts.tv_nsec / 1000000L));
}

int c_sleep_us(void)
{
    BPLONG Us = ARG(1, 1);
    struct timespec ts;
    long us = INTVAL(Us);

    if (us < 0) return BP_FALSE;
    ts.tv_sec = us / 1000000L;
    ts.tv_nsec = (us % 1000000L) * 1000L;
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR)
        ;
    return BP_TRUE;
}

/* ---------------------------------------------------------------- */
/* G6: terminal key input                                            */
/* ---------------------------------------------------------------- */

static struct termios tty_saved;
static int tty_saved_valid = 0;

/* raw mode on stdin: no line buffering, no echo, no CR/LF input
 * translation (so enter delivers 13, the documented code); On = 0
 * restores the saved state */
int c_tty_raw(void)
{
    BPLONG On = ARG(1, 1);
    struct termios t;

    if (isatty(0) != 1) return BP_FALSE;
    if (INTVAL(On)) {
        if (tcgetattr(0, &t) == -1) return BP_FALSE;
        if (!tty_saved_valid) {
            tty_saved = t;
            tty_saved_valid = 1;
        }
        t.c_iflag &= ~(ICRNL | INLCR);
        t.c_lflag &= ~(ICANON | ECHO);
        t.c_cc[VMIN] = 1;
        t.c_cc[VTIME] = 0;
        if (tcsetattr(0, TCSANOW, &t) == -1) return BP_FALSE;
    } else if (tty_saved_valid) {
        tcsetattr(0, TCSANOW, &tty_saved);
        tty_saved_valid = 0;
    }
    return BP_TRUE;
}

/* block until one byte is readable on stdin; Key = the key code 0..255
 * (13 = enter, 27 = esc) */
int c_key_wait(void)
{
    BPLONG Key = ARG(1, 1);
    unsigned char c;

    for (;;) {
        ssize_t n = read(0, &c, 1);
        if (n == 1) return unify(Key, bp_build_integer((BPLONG)c));
        if (n == 0) return BP_FALSE;                /* EOF */
        if (errno != EINTR) return BP_FALSE;
    }
}

/* wait up to TimeoutMs ms for one byte on stdin; Ready = 1 and Key =
 * the code if one arrived, Ready = 0 on timeout or EOF */
int c_key_ready(void)
{
    BPLONG TimeoutMs = ARG(1, 3);
    BPLONG Key = ARG(2, 3);
    BPLONG Ready = ARG(3, 3);
    fd_set fds;
    struct timeval tv;
    unsigned char c;
    long ms = INTVAL(TimeoutMs);
    int r;

    FD_ZERO(&fds);
    FD_SET(0, &fds);
    tv.tv_sec = ms / 1000;
    tv.tv_usec = (ms % 1000) * 1000;
    for (;;) {
        r = select(1, &fds, NULL, NULL, &tv);
        if (r >= 0) break;
        if (errno != EINTR) return BP_FALSE;
        FD_ZERO(&fds);
        FD_SET(0, &fds);
    }
    if (r == 0) return unify(Ready, bp_build_integer(0));
    for (;;) {
        ssize_t n = read(0, &c, 1);
        if (n == 1) {
            if (!unify(Key, bp_build_integer((BPLONG)c))) return BP_FALSE;
            return unify(Ready, bp_build_integer(1));
        }
        if (n == 0) return unify(Ready, bp_build_integer(0));   /* EOF */
        if (errno != EINTR) return BP_FALSE;
    }
}

/* ---------------------------------------------------------------- */
/* G2: integer-fd sockets + select                                   */

int c_sock_socket(void)
{
    BPLONG Domain = ARG(1, 3), Type = ARG(2, 3), Fd = ARG(3, 3);
    int fd;

    DEREF(Domain); DEREF(Type);
    if (!ISINT(Domain) || !ISINT(Type)) return BP_FALSE;
    fd = socket(INTVAL(Domain), INTVAL(Type), 0);
    if (fd < 0) return BP_FALSE;
    return unify(Fd, bp_build_integer(fd));
}

int c_sock_bind(void)
{
    BPLONG Fd = ARG(1, 3), Addr = ARG(2, 3), Port = ARG(3, 3);
    struct sockaddr_storage ss;
    int sslen;
    BPLONG t = Port;

    DEREF(Fd); DEREF(t);
    if (!ISINT(Fd) || !ISINT(t)) return BP_FALSE;
    if (generic_addr_from_term(Addr, &ss, &sslen) != 0) return BP_FALSE;
    if (ss.ss_family == AF_INET) ((struct sockaddr_in *)&ss)->sin_port = htons(INTVAL(t));
    else ((struct sockaddr_in6 *)&ss)->sin6_port = htons(INTVAL(t));
    return (bind(INTVAL(Fd), (struct sockaddr *)&ss, sslen) == 0) ? BP_TRUE : BP_FALSE;
}

int c_sock_listen(void)
{
    BPLONG Fd = ARG(1, 2), Backlog = ARG(2, 2);

    DEREF(Fd); DEREF(Backlog);
    if (!ISINT(Fd) || !ISINT(Backlog)) return BP_FALSE;
    return (listen(INTVAL(Fd), INTVAL(Backlog)) == 0) ? BP_TRUE : BP_FALSE;
}

int c_sock_accept(void)
{
    BPLONG Fd = ARG(1, 2), ClientFd = ARG(2, 2);
    int cfd;

    DEREF(Fd);
    if (!ISINT(Fd)) return BP_FALSE;
    cfd = accept(INTVAL(Fd), NULL, NULL);
    if (cfd < 0) return BP_FALSE;
    return unify(ClientFd, bp_build_integer(cfd));
}

int c_sock_connect(void)
{
    BPLONG Fd = ARG(1, 3), Addr = ARG(2, 3), Port = ARG(3, 3);
    struct sockaddr_storage ss;
    int sslen;
    BPLONG t = Port;

    DEREF(Fd); DEREF(t);
    if (!ISINT(Fd) || !ISINT(t)) return BP_FALSE;
    if (generic_addr_from_term(Addr, &ss, &sslen) != 0) return BP_FALSE;
    if (ss.ss_family == AF_INET) ((struct sockaddr_in *)&ss)->sin_port = htons(INTVAL(t));
    else ((struct sockaddr_in6 *)&ss)->sin6_port = htons(INTVAL(t));
    return (connect(INTVAL(Fd), (struct sockaddr *)&ss, sslen) == 0) ? BP_TRUE : BP_FALSE;
}

int c_sock_send(void)
{
    BPLONG Fd = ARG(1, 3), Bytes = ARG(2, 3), Sent = ARG(3, 3);
    char *b;
    long len;
    ssize_t r;

    DEREF(Fd);
    if (!ISINT(Fd)) return BP_FALSE;
    b = generic_bytes_from_term(Bytes, &len);
    if (b == NULL) return BP_FALSE;
    r = write(INTVAL(Fd), b, len);   /* write: sockets AND pipes */
    free(b);
    if (r < 0) return BP_FALSE;
    return unify(Sent, bp_build_integer(r));
}

int c_sock_recv(void)
{
    BPLONG Fd = ARG(1, 4), Max = ARG(2, 4), Bytes = ARG(3, 4), Recvd = ARG(4, 4);
    char *b;
    ssize_t r;
    int ok;

    DEREF(Fd); DEREF(Max);
    if (!ISINT(Fd) || !ISINT(Max)) return BP_FALSE;
    b = (char *)malloc(INTVAL(Max) + 1);
    if (b == NULL) return BP_FALSE;
    r = read(INTVAL(Fd), b, INTVAL(Max));   /* read: sockets AND pipes */
    ok = (r >= 0) ? unify(Bytes, generic_bytes_to_list(b, r)) : BP_FALSE;
    free(b);
    if (r < 0) return BP_FALSE;
    if (ok != BP_TRUE) return BP_FALSE;
    return unify(Recvd, bp_build_integer(r));
}

int c_sock_sendto(void)
{
    BPLONG Fd = ARG(1, 5), Bytes = ARG(2, 5), Addr = ARG(3, 5), Port = ARG(4, 5), Sent = ARG(5, 5);
    struct sockaddr_storage ss;
    int sslen;
    char *b;
    long len;
    ssize_t r;
    BPLONG t = Port;

    DEREF(Fd); DEREF(t);
    if (!ISINT(Fd) || !ISINT(t)) return BP_FALSE;
    if (generic_addr_from_term(Addr, &ss, &sslen) != 0) return BP_FALSE;
    if (ss.ss_family == AF_INET) ((struct sockaddr_in *)&ss)->sin_port = htons(INTVAL(t));
    else ((struct sockaddr_in6 *)&ss)->sin6_port = htons(INTVAL(t));
    b = generic_bytes_from_term(Bytes, &len);
    if (b == NULL) return BP_FALSE;
    r = sendto(INTVAL(Fd), b, len, 0, (struct sockaddr *)&ss, sslen);
    free(b);
    if (r < 0) return BP_FALSE;
    return unify(Sent, bp_build_integer(r));
}

int c_sock_recvfrom(void)
{
    BPLONG Fd = ARG(1, 6), Max = ARG(2, 6), Bytes = ARG(3, 6), Addr = ARG(4, 6),
           Port = ARG(5, 6), Recvd = ARG(6, 6);
    char *b;
    ssize_t r;
    struct sockaddr_storage ss;
    socklen_t slen = sizeof(ss);
    int ok;

    DEREF(Fd); DEREF(Max);
    if (!ISINT(Fd) || !ISINT(Max)) return BP_FALSE;
    b = (char *)malloc(INTVAL(Max) + 1);
    if (b == NULL) return BP_FALSE;
    r = recvfrom(INTVAL(Fd), b, INTVAL(Max), 0, (struct sockaddr *)&ss, &slen);
    ok = BP_TRUE;
    if (r >= 0) {
        if (unify(Bytes, generic_bytes_to_list(b, r)) != BP_TRUE) ok = BP_FALSE;
        if (unify(Addr, generic_addr_to_list((struct sockaddr *)&ss)) != BP_TRUE) ok = BP_FALSE;
        if (unify(Port, bp_build_integer(generic_port_of((struct sockaddr *)&ss))) != BP_TRUE) ok = BP_FALSE;
        if (unify(Recvd, bp_build_integer(r)) != BP_TRUE) ok = BP_FALSE;
    }
    free(b);
    if (r < 0 || ok != BP_TRUE) return BP_FALSE;
    return BP_TRUE;
}

int c_sock_setopt_int(void)
{
    BPLONG Fd = ARG(1, 4), Level = ARG(2, 4), Opt = ARG(3, 4), Val = ARG(4, 4);
    int v;

    DEREF(Fd); DEREF(Level); DEREF(Opt); DEREF(Val);
    if (!ISINT(Fd) || !ISINT(Level) || !ISINT(Opt) || !ISINT(Val)) return BP_FALSE;
    v = INTVAL(Val);
    return (setsockopt(INTVAL(Fd), INTVAL(Level), INTVAL(Opt), &v, sizeof(v)) == 0)
           ? BP_TRUE : BP_FALSE;
}

int c_sock_nonblock(void)
{
    BPLONG Fd = ARG(1, 1);
    int flags;

    DEREF(Fd);
    if (!ISINT(Fd)) return BP_FALSE;
    flags = fcntl(INTVAL(Fd), F_GETFL, 0);
    if (flags < 0) return BP_FALSE;
    return (fcntl(INTVAL(Fd), F_SETFL, flags | O_NONBLOCK) == 0) ? BP_TRUE : BP_FALSE;
}

int c_sock_close(void)
{
    BPLONG Fd = ARG(1, 1);

    DEREF(Fd);
    if (!ISINT(Fd)) return BP_FALSE;
    return (close(INTVAL(Fd)) == 0) ? BP_TRUE : BP_FALSE;
}

/* select(ReadFds, TimeoutMs, Ready): one readiness primitive.
   TimeoutMs < 0 blocks; 0 polls; > 0 waits at most that many ms. */
int c_select(void)
{
    BPLONG Fds = ARG(1, 3), TimeoutMs = ARG(2, 3), Ready = ARG(3, 3);
    fd_set rfds;
    struct timeval tv, *tvp;
    int maxfd = -1, rc;
    BPLONG lst, out, out_ptr;
    BPLONG t = TimeoutMs;

    FD_ZERO(&rfds);
    lst = Fds;
    DEREF(lst);
    while (ISLIST(lst)) {
        BPLONG fd = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst));
        DEREF(fd);
        if (!ISINT(fd)) return BP_FALSE;
        if (INTVAL(fd) > maxfd) maxfd = INTVAL(fd);
        FD_SET(INTVAL(fd), &rfds);
        lst = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst) + 1);
        DEREF(lst);
    }
    DEREF(t);
    if (!ISINT(t)) return BP_FALSE;
    if (INTVAL(t) < 0) {
        tvp = NULL;
    } else {
        tv.tv_sec = INTVAL(t) / 1000;
        tv.tv_usec = (INTVAL(t) % 1000) * 1000;
        tvp = &tv;
    }
    if (maxfd < 0) {   /* nothing to wait on: return an empty list */
        return unify(Ready, nil_sym);
    }
    rc = select(maxfd + 1, &rfds, NULL, NULL, tvp);
    if (rc < 0) return BP_FALSE;
    out = nil_sym;
    out_ptr = nil_sym;
    lst = Fds;
    DEREF(lst);
    while (ISLIST(lst)) {
        BPLONG fd = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst));
        DEREF(fd);
        if (ISINT(fd) && FD_ISSET(INTVAL(fd), &rfds)) {
            BPLONG cell = bp_build_list();
            if (out_ptr == nil_sym) out = cell; else unify(bp_get_cdr(out_ptr), cell);
            unify(bp_get_car(cell), fd);
            out_ptr = cell;
        }
        lst = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst) + 1);
        DEREF(lst);
    }
    if (out_ptr != nil_sym) unify(bp_get_cdr(out_ptr), nil_sym);
    return unify(Ready, out);
}

/* ---------------------------------------------------------------- */
/* G4: process control (the satext fork/exec pattern, generalized)   */

int c_proc_spawn(void)
{
    BPLONG Cmd = ARG(1, 5), Argv = ARG(2, 5), Pid = ARG(3, 5),
           InFd = ARG(4, 5), OutFd = ARG(5, 5);
    char cmd[4096];
    char *argv[64];
    int argc = 0, i;
    BPLONG lst;
    int p[2], q[2];   /* p: parent -> child stdin; q: child stdout -> parent */
    pid_t pid;
    BPLONG t = Cmd;

    DEREF(t);
    if (pp_str_to_c_str(t, cmd, sizeof(cmd)) == BP_ERROR) return BP_FALSE;
    lst = Argv;
    DEREF(lst);
    while (ISLIST(lst) && argc < 62) {
        BPLONG a = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst));
        char tmp[4096];
        DEREF(a);
        if (pp_str_to_c_str(a, tmp, sizeof(tmp)) == BP_ERROR) return BP_FALSE;
        argv[argc++] = strdup(tmp);
        lst = FOLLOW((BPLONG_PTR)UNTAGGED_ADDR(lst) + 1);
        DEREF(lst);
    }
    if (!ISNIL(lst)) { for (i = 0; i < argc; i++) free(argv[i]); return BP_FALSE; }
    argv[argc] = NULL;

    if (pipe(p) != 0 || pipe(q) != 0) {
        for (i = 0; i < argc; i++) free(argv[i]);
        return BP_FALSE;
    }
    pid = fork();
    if (pid < 0) {
        close(p[0]); close(p[1]); close(q[0]); close(q[1]);
        for (i = 0; i < argc; i++) free(argv[i]);
        return BP_FALSE;
    }
    if (pid == 0) {
        int n = open("/dev/null", O_RDONLY);
        /* child: p[0] is stdin, q[1] is stdout */
        dup2(p[0], 0);
        dup2(q[1], 1);
        if (n >= 0) dup2(n, 2);
        signal(SIGPIPE, SIG_IGN);
        {
            int j;
            for (j = 3; j < 1024; j++) close(j);
        }
        execvp(cmd, argv);
        _exit(127);
    }
    close(p[0]); close(q[1]);
    for (i = 0; i < argc; i++) free(argv[i]);
    if (unify(Pid, bp_build_integer(pid)) != BP_TRUE) return BP_FALSE;
    if (unify(InFd, bp_build_integer(p[1])) != BP_TRUE) return BP_FALSE;
    return unify(OutFd, bp_build_integer(q[0]));
}

int c_proc_wait(void)
{
    BPLONG Pid = ARG(1, 2), Rc = ARG(2, 2);
    int st;
    pid_t r;

    DEREF(Pid);
    if (!ISINT(Pid)) return BP_FALSE;
    r = waitpid(INTVAL(Pid), &st, 0);
    if (r < 0) return BP_FALSE;
    return unify(Rc, bp_build_integer(WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st)));
}

int c_proc_kill(void)
{
    BPLONG Pid = ARG(1, 2), Sig = ARG(2, 2);

    DEREF(Pid); DEREF(Sig);
    if (!ISINT(Pid) || !ISINT(Sig)) return BP_FALSE;
    return (kill(INTVAL(Pid), INTVAL(Sig)) == 0) ? BP_TRUE : BP_FALSE;
}

/* ---------------------------------------------------------------- */

void Cboot_generic(void)
{
    insert_cpred("c_so_open", 2, c_so_open);
    insert_cpred("c_so_sym", 3, c_so_sym);
    insert_cpred("c_so_call", 4, c_so_call);
    insert_cpred("c_so_close", 1, c_so_close);
    insert_cpred("c_buf_alloc", 2, c_buf_alloc);
    insert_cpred("c_buf_free", 1, c_buf_free);
    insert_cpred("c_buf_peek", 3, c_buf_peek);
    insert_cpred("c_buf_poke", 2, c_buf_poke);
    insert_cpred("c_now_ms", 1, c_now_ms);
    insert_cpred("c_mono_ms", 1, c_mono_ms);
    insert_cpred("c_sleep_us", 1, c_sleep_us);
    insert_cpred("c_tty_raw", 1, c_tty_raw);
    insert_cpred("c_key_wait", 1, c_key_wait);
    insert_cpred("c_key_ready", 3, c_key_ready);
    insert_cpred("c_sock_socket", 3, c_sock_socket);
    insert_cpred("c_sock_bind", 3, c_sock_bind);
    insert_cpred("c_sock_listen", 2, c_sock_listen);
    insert_cpred("c_sock_accept", 2, c_sock_accept);
    insert_cpred("c_sock_connect", 3, c_sock_connect);
    insert_cpred("c_sock_send", 3, c_sock_send);
    insert_cpred("c_sock_recv", 4, c_sock_recv);
    insert_cpred("c_sock_sendto", 5, c_sock_sendto);
    insert_cpred("c_sock_recvfrom", 6, c_sock_recvfrom);
    insert_cpred("c_sock_setopt_int", 4, c_sock_setopt_int);
    insert_cpred("c_sock_nonblock", 1, c_sock_nonblock);
    insert_cpred("c_sock_close", 1, c_sock_close);
    insert_cpred("c_select", 3, c_select);
    insert_cpred("c_proc_spawn", 5, c_proc_spawn);
    insert_cpred("c_proc_wait", 2, c_proc_wait);
    insert_cpred("c_proc_kill", 2, c_proc_kill);
}
