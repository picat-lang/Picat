/*
 * browser_stub.c -- browser-only glue, staged into build/stage/ by the
 * webasm Makefile.  Keeps emu/ untouched while providing the entry
 * points the web page drives the interpreter with.
 */

#include "bprolog.h"
#include "extern_decl.h"
#include <emscripten.h>

#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>

/* ---- stopping a running program from the page -------------------------
 *
 * The page's Run button doubles as the STOP button while a program
 * runs (red, "Stop"): clicking it sets the page global
 * window.__picatStop = true.  This file provides the mechanism that
 * turns the flag into an ended run:
 *
 *   browser_rerun arms br_stop_armed and setjmp's br_stop_jmp around
 *   bp_call_term, and the two Asyncify yield points below (c_gfx_sleep
 *   and c_sleep_us -- the ONLY emscripten_sleep callers in the whole
 *   wasm build; nothing in emu/ sleeps) check the flag through
 *   br_check_stop before and after every sleep.  When the flag is up,
 *   br_check_stop longjmps back into browser_rerun, which returns
 *   BR_STOP_RC (130, the 128+SIGINT convention) to the page's ccall
 *   like any normal return -- the await in doRun settles and the run
 *   is reported as stopped.
 *
 * TWO stop channels, for the two ways a page drives the interpreter:
 *
 *   the window global window.__picatStop -- page-wide, shared by every
 *   module instance on the page (what the editor page and ui.html use,
 *   one interpreter per page);
 *
 *   the per-instance file /picat_stop in the module's OWN MEMFS --
 *   what picat-dom.js uses, because a host page can mount SEVERAL
 *   interpreters (each PicatWasm() call is its own instance with its
 *   own filesystem) and a global would stop them all.  The library
 *   writes /picat_stop into the one module it wants to end; the file
 *   is MEMFS, so the check is a memory lookup.  A fresh instance
 *   never has the file (a fresh MEMFS), so no clearing is needed.
 *
 * Why a longjmp out of the middle of the run is safe HERE: the page
 * builds a FRESH interpreter for every Run (freshInterpreter drops the
 * module and rebuilds it), so an abandoned VM is never reused -- the
 * stopped module is simply discarded by the next Run.  browser_rerun
 * itself returns through its normal epilogue, so the Asyncify/ccall
 * machinery sees the call complete and resolves the page's promise.
 *
 * LIMITATION (inherent to single-threaded wasm): the flag is only
 * read at yield points, so a program that never suspends -- one long
 * synchronous computation with no sleep -- blocks the main thread and
 * cannot be interrupted at all (the click cannot even be processed
 * until the run ends).  Anything that yields to the browser (a frame
 * loop, an examination, a sleep_ms loop -- i.e. every animation
 * example) stops within one sleep of the click. */

#define BR_STOP_RC 130   /* the page (finishRun) recognises this rc */

static jmp_buf br_stop_jmp;
static int br_stop_armed = 0;

/* the per-instance stop file, in this module's own MEMFS.  fopen is
 * cheap on MEMFS (an in-memory lookup), and the check runs at most
 * twice per yield. */
static int br_stop_file(void)
{
    FILE *f = fopen("/picat_stop", "rb");
    if (!f) return 0;
    fclose(f);
    return 1;
}

/* Called at the yield points: if a run is armed and the page has asked
 * to stop, longjmp back into browser_rerun.  The EM_ASM reads the page
 * global directly (no export needed); under a non-browser host there
 * is no window and the flag is simply never up.  The file channel is
 * per-instance (see the channel notes above). */
static void br_check_stop(void)
{
    if (!br_stop_armed) return;
    int stopped = EM_ASM_INT({
        return (typeof window !== 'undefined' &&
                window.__picatStop === true) ? 1 : 0;
    });
    if (!stopped) stopped = br_stop_file();
    if (stopped) longjmp(br_stop_jmp, 1);
}

/* bp.gfx_sleep/1 -- the yield the Picat graphics examination loop
 * (lib2/gfx_web.pi examine2d) calls to hand control back to the browser.
 * Under Asyncify (-sASYNCIFY=1, webasm/Makefile) emscripten_sleep
 * unwinds the wasm stack to the event loop, so the page repaints the
 * canvas and dispatches mouse/wheel/key input while the loop "sleeps";
 * the interpreter resumes on the next event-loop turn.  generic.c's
 * sleep predicates (c_sleep_us) are not part of the wasm build, so this
 * provides the yield; it is registered from Cboot_thread, a boot hook
 * that runs in the browser (the thread predicates themselves are absent
 * there). */
int c_gfx_sleep(void)
{
    BPLONG Ms = ARG(1, 1);
    long ms = (long) INTVAL(Ms);
    if (ms < 0) ms = 0;
    br_check_stop();
    emscripten_sleep((int) ms);
    br_check_stop();
    return BP_TRUE;
}

/* bp.gfx_show/0 -- raise the browser graphics pane (the overlay canvas)
 * so an examination is visible while it runs.  examine2d calls it once
 * when it starts.  Under node (the headless runner) there is no window,
 * so the guard makes it a no-op; in the browser it calls the page's
 * gfxShow(true), which sizes the canvas, seeds /gfx_events and
 * /gfx_canvas and starts the frame loop.  The page's JS event loop runs
 * while the examination sleeps (Asyncify), so the raised pane repaints
 * and dispatches the mouse/wheel/key input the loop reads back from
 * /gfx_events. */
int c_gfx_show(void)
{
    EM_ASM({ if (typeof window !== 'undefined' && window.gfxShow) window.gfxShow(true); });
    return BP_TRUE;
}

/* bp.gfx_now/1 -- the monotonic millisecond clock the browser graphics
 * library needs.  lib2/gfx_web.pi imports no module (the wasm build
 * carries neither timex nor generic.c, so timex:mono_ms and generic.c's
 * c_now_ms are both unavailable there), yet the frame loop needs a clock
 * for three things: pacing show() to ~60 fps the way gl3d_show does
 * natively, bounding wait/1 and wait_key/1, and the fps report.
 * emscripten_get_now() is monotonic (it does not follow the wall clock)
 * and works under node as well as in the browser, so the headless page
 * test exercises the same path.  Returned as an integer millisecond: the
 * value is ms since the page loaded, far inside the 1-word int range for
 * any session, so no bigint is ever needed -- MAKE_INT_OR_BIGINT keeps
 * that honest rather than assuming it. */
int c_gfx_now(void)
{
    BPLONG r = ARG(1, 1);
    return unify(r, MAKE_INT_OR_BIGINT((BPLONG) emscripten_get_now()));
}

/* bp.gfx_dump/2 -- write the current scene as a P6 PPM (the library's
 * dump/1 and dump/2).  The native library reads its GLX back buffer; the
 * browser has none, so the page (window.gfxDump in
 * webasm/browser/index.html) renders the current /gfx_frame into an
 * offscreen canvas of the window's own size and writes that.
 *
 * It is called SYNCHRONOUSLY from here rather than driven by the page's
 * requestAnimationFrame loop, because that loop is stopped whenever the
 * overlay is hidden -- and a program dumps its finished scene exactly
 * when the pane is going away, so a loop-driven dump would hang it on a
 * frame that never comes.
 *
 * The target path travels through /gfx_dump (a file the library writes
 * first) because the FFI marshals numbers, not Picat strings; only the
 * two dimensions come through as arguments.  Under node there is no
 * page, so the call is a no-op -- as it is for gfx_show. */
int c_gfx_dump(void)
{
    BPLONG Wc = ARG(1, 2), Hc = ARG(2, 2);
    long w = (long) INTVAL(Wc), h = (long) INTVAL(Hc);
    EM_ASM({
        if (typeof window !== 'undefined' && window.gfxDump) {
            try {
                var p = M.FS.readFile('/gfx_dump', {encoding: 'utf8'});
                window.gfxDump(p.trim(), $0, $1);
            } catch (e) { /* the library may not have written the path */ }
        }
    }, w, h);
    return BP_TRUE;
}

/* bp.c_now_ms/1, bp.c_mono_ms/1 and bp.c_sleep_us/1 -- the three C
 * predicates lib2/timex.pi wraps (now_ms, mono_ms, sleep_ms, usleep).
 * They live in generic.c, which is NOT part of the wasm build, so
 * timex was unusable in the browser: the module loaded but every call
 * died on an unregistered predicate.  Re-registering them here makes
 * timex work unchanged, which is what lets the animation examples
 * (balls, watch, knight_tour, graphics_tour, matshow_demo, chirp -- all
 * of which import timex) run in the browser at all.
 *
 * BOTH clock predicates return emscripten_get_now(), the monotonic
 * milliseconds since the page loaded.  The native distinguishes them --
 * CLOCK_REALTIME for now_ms, CLOCK_MONOTONIC for mono_ms -- and the
 * browser could too, except that BPLONG is a 32-bit long in this build
 * (emu/basic.h takes the 64-bit typedef only under M64BITS, which wasm32
 * is not).  A wall-clock millisecond count is about 1.8e12 and does not
 * fit, so the honest choice is the monotonic clock for both: it is what
 * every caller here actually needs (balls.pi seeds its RNG from now_ms;
 * nothing measures an interval with mono_ms that now_ms could not), and
 * it cannot overflow.  A wall clock would need a bigint return path.
 *
 * c_sleep_us is the Asyncify yield, in microseconds rounded UP to the
 * millisecond the sleep granularity is.  Negative is refused, as the
 * native refuses it. */
int c_now_ms(void)
{
    BPLONG r = ARG(1, 1);
    return unify(r, MAKE_INT_OR_BIGINT((BPLONG) emscripten_get_now()));
}

int c_mono_ms(void)
{
    BPLONG r = ARG(1, 1);
    return unify(r, MAKE_INT_OR_BIGINT((BPLONG) emscripten_get_now()));
}

int c_sleep_us(void)
{
    BPLONG Uc = ARG(1, 1);
    long us = (long) INTVAL(Uc);
    if (us < 0) return BP_FALSE;
    br_check_stop();
    emscripten_sleep((us + 999) / 1000);
    br_check_stop();
    return BP_TRUE;
}

/* thread.c (pthreads) is not available in the browser: the thread()
 * and friends predicates are simply not registered. */
void Cboot_thread(void)
{
    insert_cpred("gfx_sleep", 1, c_gfx_sleep);
    insert_cpred("gfx_show", 0, c_gfx_show);
    insert_cpred("gfx_now", 1, c_gfx_now);
    insert_cpred("gfx_dump", 2, c_gfx_dump);
    insert_cpred("c_now_ms", 1, c_now_ms);
    insert_cpred("c_mono_ms", 1, c_mono_ms);
    insert_cpred("c_sleep_us", 1, c_sleep_us);
}

/*
 * Browser entry points (exported to JS):
 *
 *   browser_boot(picatpath) -- one-time runtime initialization with
 *   -p picatpath.  The command line carries a fixed program file,
 *   /user_code.pi, so every subsequent browser_rerun() executes
 *   whatever the page has written there.  No program is run yet.
 *
 *   browser_rerun(args)     -- execute $bp_first_call again:
 *   compile/load /user_code.pi and call its main (or the goal given
 *   with -g).  May be called repeatedly (initialize_bprolog is
 *   guarded, so only the boot call does any initialization).  The
 *   args string carries the rest of the native command line
 *   (picat [[-path Path] | [-p P] | [-s S] | [-b B] | [-g Goal] |
 *   [-c] | [-d] | [-log] | [--help] | [--version]]* File A1 A2 ...):
 *   tokens are whitespace-separated with ' and " grouping; the flags
 *   (and their values) are positioned BEFORE the fixed main file and
 *   the remaining non-flag tokens after it, exactly like the native
 *   CLI, so -g Goal runs Goal in place of main and trailing tokens
 *   reach main(A1,...,An) via command_line.  The command line is
 *   re-scanned by init_loading on every run (after the main_args
 *   list is reset, since add_main_arg prepends), which handles
 *   -c/-log/-g and the positionals per run; the memory-size flags
 *   -p/-s/-b are accepted and positioned but stay boot-time only.
 *   --help/--version print and stop; -c skips the run (browser_lint
 *   still follows, which is the compile+lint-only semantics).
 *
 * The page must keep the module line of /user_code.pi consistent
 * with the file name (rewrite it to "module user_code." if the
 * user's code declares any other module).
 */

void browser_boot(const char *picatpath)
{
    char *argv[5] = { (char *)"picatwasm", (char *)"-p",
                      (char *)picatpath, (char *)"/user_code.pi", 0 };

    /* /tmp must exist for the lint's stderr capture (err_hook.c's
       err_capture_stderr mkstemp()s a file under TMPDIR, default
       /tmp): the MEMFS may not have it, and without the capture the
       run's error messages would never reach browser_lint().  EEXIST
       is fine. */
    mkdir("/tmp", 0755);

    initialize_bprolog(4, argv);
}

/* CLI flags that take a value (the next argv token), per the native
   usage line.  -path/-p/-s/-b are boot-time only in the browser (the
   runtime is initialized once at browser_boot); they are accepted and
   positioned like the native CLI but have no per-run effect. */
static int br_takes_value(const char *t)
{
    return strcmp(t, "-path") == 0 || strcmp(t, "-p") == 0 ||
           strcmp(t, "-s") == 0 || strcmp(t, "-b") == 0 ||
           strcmp(t, "-g") == 0;
}

#define BR_MAX_TOKS 64

int browser_rerun(const char *args)
{
    char *tok[BR_MAX_TOKS];
    int consumed[BR_MAX_TOKS];
    char *argv[BR_MAX_TOKS + 3];
    int ntok = 0, argc = 0, i, rc, check_only = 0, show_help = 0;
    const char *p = args;

    for (i = 0; i < BR_MAX_TOKS; i++) consumed[i] = 0;

    /* tokenize: whitespace-separated; ' and " group (quotes stripped) */
    while (*p && ntok < BR_MAX_TOKS) {
        char buf[1024];
        int bl = 0, q = 0;
        while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
        if (!*p) break;
        while (*p && (q || (*p != ' ' && *p != '\t' &&
                            *p != '\n' && *p != '\r'))) {
            if (q && *p == q) { q = 0; p++; continue; }
            if (!q && (*p == '\'' || *p == '"')) { q = *p++; continue; }
            if (bl < (int)sizeof(buf) - 1) buf[bl++] = *p;
            p++;
        }
        buf[bl] = '\0';
        tok[ntok++] = strdup(buf);
    }

    /* pass 1: mark the flags (and the values they consume) */
    for (i = 0; i < ntok; i++) {
        if (tok[i][0] == '-' && tok[i][1] != '\0') {
            consumed[i] = 1;
            if (br_takes_value(tok[i]) && i + 1 < ntok)
                consumed[i + 1] = 1;
        }
    }

    for (i = 0; i < ntok; i++) {
        if (strcmp(tok[i], "--version") == 0) show_help = 1;
        else if (strcmp(tok[i], "--help") == 0) show_help = 2;
        else if (strcmp(tok[i], "-c") == 0) check_only = 1;
    }
    if (show_help) {   /* the native CLI prints and exits here */
        printf("Picat experimental, built on %s (commit %s), "
               "based on Picat 4.0\n", PICAT_BUILD_DATE,
               PICAT_BUILD_COMMIT);
        if (show_help == 2)
            printf("usage: picat [[-path Path] | [-p P] | [-s S] | [-b B] | "
                   "[-g Goal] | [-c] | [-d] | [-log] | [--help] | "
                   "[--version]]* PicatMainFileName A1 A2 ...\n");
        for (i = 0; i < ntok; i++) free(tok[i]);
        return 0;
    }

    /* rebuild the command line: flags (with their values, in order)
       before the fixed main file, the remaining tokens after it --
       the native CLI shape */
    argv[argc++] = (char *)"picatwasm";
    for (i = 0; i < ntok && argc < BR_MAX_TOKS + 1; i++)
        if (consumed[i]) argv[argc++] = tok[i];
    argv[argc++] = (char *)"/user_code.pi";
    for (i = 0; i < ntok && argc < BR_MAX_TOKS + 1; i++)
        if (!consumed[i]) argv[argc++] = tok[i];
    argv[argc] = 0;

    /* fresh command line for $bp_first_call: reset the main_args list
       (add_main_arg prepends) and re-run the init_loading arg scan,
       which handles -c/-log/-g and the positionals per run (and
       re-remembers the main file for the lint) */
    main_args = nil_sym;
    init_loading(argc, argv);

    for (i = 0; i < ntok; i++) free(tok[i]);

    if (check_only) {   /* lint only, no run: browser_lint (which the
                           page calls after browser_rerun) provides the
                           structural lint output; the undefined-name
                           check needs the run and is skipped */
        fflush(stdout);
        return 0;
    }

    use_gl_getline = 0;
    /* the stop mechanism (see the top of this file): arm the yield-point
       checks and set the landing point.  A longjmp from a yield point
       returns here with rc = BR_STOP_RC; the abandoned VM is discarded
       by the next Run (the page builds a fresh interpreter every time). */
    br_stop_armed = 1;
    if (setjmp(br_stop_jmp) == 0)
        rc = bp_call_term(ADDTAG(insert_sym("$bp_first_call", 14, 0), ATM));
    else
        rc = BR_STOP_RC;
    br_stop_armed = 0;
    /* layer 1 (of 2) of output: push the C stdio FILE buffer down to
       fd 1.  The emscripten tty buffer below fd 1 is drained from the
       JS side (see flushRunOutput in browser/index.html). */
    fflush(stdout);
    return rc;
}

/*
 * browser_lint() -- run the source-level lint (emu/err_hook.c) on
 * /user_code.pi after a run, exactly like the native path does from
 * main()'s tail: dump the captured stderr (the run's error messages,
 * which the capture holds back from the terminal until here), then
 * print the *** lint: line N: ... diagnostics.  The page calls this
 * after every browser_rerun and drains the output afterwards; the
 * lint resets itself for the next run.
 */
void browser_lint(void)
{
    extern int err_lint_main_file(void);
    extern void err_lint_reset(void);

    err_lint_main_file();
    err_lint_reset();
}

#ifdef SAT
/*
 * satext (the fork/exec external-solver layer, emu/satext.c) cannot
 * exist in a browser.  These stubs keep the built-in kissat path
 * (satext_ext_prepare() == 0 means "no external solver") and silence
 * the mirroring of clauses to an external CNF file.  The real
 * declarations are in emu/extern_decl.h.
 */
int satext_ext_prepare(void)
{
    return 0;   /* no external solver available */
}

int satext_ext_mirroring(void)
{
    return 0;
}

int satext_ext_run(void)
{
    return -1;  /* never reached: prepare says off */
}

int satext_ext_status(void)
{
    return 0;   /* unknown */
}

int satext_ext_model_value(int varnum)
{
    (void)varnum;
    return 0;
}

void satext_record_result(int st)
{
    (void)st;
}

void satext_clear_last_status(void)
{
}

void ext_cnf_reset(void)
{
}

void ext_cnf_set_mirroring(int on)
{
    (void)on;
}

void ext_cnf_push_lit(int32_t v)
{
    (void)v;
}

void ext_cnf_end_clause(void)
{
}

void Cboot_satext(void)
{
    /* external-solver predicates are not registered */
}
#endif
