# Description

This is an Answer Set Programms to Picat transpiler (source to source translator).

The transpiler is described in <a href="https://cgi.cse.unsw.edu.au/~eptcs/paper.cgi?ICLP2026.21" target="_blank" rel="noopener noreferrer">a paper accepted at ICLP 2026</a>.

In addition a source to source compiler that takes Picat code with (now a single) ASP block and converts it into a picat source that uses the constraints defined in ASP in addition to the ones defined in Picat.  

# How to use the Picat with embedded ASP transpiler (PICASP)

picat picasp.pi examples/asp_embedded_in_picat.pi #using sat(default)

or

picat picasp.pi cp examples/asp_embedded_in_picat.pi #using cp

# Pure-Picat embedded-ASP flow (no external programs)

<a href="picasp.pi" target="_blank" rel="noopener noreferrer">picasp.pi</a> (v0.2) is a thin pure-Picat driver: it calls
`aspic_prep` in-process (the in-process transpiler <a href="aspic_gen.pi" target="_blank" rel="noopener noreferrer">aspic_gen.pi</a>),
writes `t.pi` (the final program) and <a href="aspic_runtime.pi" target="_blank" rel="noopener noreferrer">aspic_runtime.pi</a> (generated
from the template, with the chosen backend) into the working
directory, and runs `t.pi`.  No `cpp`, python, `sed` or forked
`picat` is involved.  The same flow is also available in two
explicit `picat` runs:

    picat aspic_prep.pi pre SRC.pi LIBDIR OUT.pi aspic_runtime_template.pi sat
    (cd LIBDIR and) picat OUT.pi

 * stage 1 (<a href="aspic_prep.pi" target="_blank" rel="noopener noreferrer">aspic_prep.pi</a>, with the in-process transpiler
   <a href="aspic_gen.pi" target="_blank" rel="noopener noreferrer">aspic_gen.pi</a>): substitutes `#define NAME value` lines, extracts
   every `asp ... end` block — the marker is a bare `asp` as the
   final word of a line, scanned over the comment-blanked source, so
   comment text and `asp(...)` predicate calls (PICASP library style)
   are never interpreted — transpiles
   each block in-process, splices the generated predicates and a
   constraint-library import after the last `import`, replaces each
   block by a call to its `aspic_N(ASPIC_OPT_N)` predicate, writes
   `OUT.pi` and generates `LIBDIR/aspic_runtime.pi` from the template
   (in place of the `sed` step; `ASPIC_CONSTRAINTS_LIB` becomes `sat`
   or `cp`).  `#if`/`#ifdef`/`#include` are rejected with a clear error.
 * stage 2: an ordinary Picat program (imports `aspic_runtime.`), runs
   on any Picat build — including the browser build, where
   `aspic_prep`'s `main` (fixed web-FS paths) is what the page stages.

The blocks are numbered from 1 in BOTH flows (aspic_prep and picasp): the
Nth `asp ... end` block is replaced by `aspic_N(ASPIC_OPT_N)`, and the
block's objective variable is that same `ASPIC_OPT_N` — an
`aspic_solve_sub(ASPIC_OPT_N)` call in the surrounding code must reference
exactly that N. Passing a variable of a different name gives the solver a
variable that appears in no constraint, which stops with
`free_var_not_allowed`.

The constraint library is `sat` by default; a `#constr cp` line
(outside the `asp` block) switches to the picat CP solver — the
32-bit (browser/wasm32) build needs this for large instances, since
the built-in 32-bit kissat caps its clause arena at 1 GB while the CP
solver has no such cap (e.g. N=200 queens: `sat` runs out of arena,
`cp` solves it).

`aspic_gen` seeds a fresh runtime per run (`aspic_seed_bump()` at the
head of every generated predicate), so re-running in one interpreter
does not replay stale asserted rules.

Example (8 queens, identical result to the `picasp` flow):

    picat aspic_prep.pi pre examples/asp_embedded_in_picat-queens.pi . out.pi aspic_runtime_template.pi sat
    picat out.pi

# How to use the ASP to Picat transpiler (ASPIC)

## a) Using a convenience script

picat -log aspic.pi ASPFILE1.lp ASPFILE2.lp

## b) or with explicit calls:

picat -log aspic_transpiler.pi run ASPFILE.lp 2>tmpfile.pi

picat -log tmpfile.pi 2>&1

(the "run" keyword selects the transpile mode; "cp"/"sat"/"all" etc. are
alternatives, see below)

## c) or using an alias:

It is convenient to define an alias
```
alias aspic="picat -log aspic.pi "
```
and then use: aspic ASPFILE.lp 

The examples below assume this alias. Otherwise just replace manually
"aspic" with "picat -log aspic.pi" in the examples.

# Choice between cp and sat

Picat can use multiple libraries for solving constraint models. Aspic
supports now sat (default, being usually the fastest) 
and cp (much faster for selected problems like the jobshop scheduling).

To specify one of those just use it as the first argument to aspic, before
the list of lp files.

```
aspic sat ASPFILE.lp
aspic cp ASPFILE.lp
```

# Generating all solutions:

To generate all solutions, instead of a single one, add "all" when calling ASPIC:

```
# all solutions, using sat
aspic all ASPFILE.lp

#all solutions, with explicit choice of the constraints library
aspic sat/all ASPFILE.lp
aspic cp/all ASPFILE.lp

```


# Show
The annotation #show is not yet implemented, 
instead you can use the script show, like this

aspic ASPFILE.lp | grep solution | ./show predicate

where predicate is the one you are interested in.

Complete example:
```
$ picat -log aspic.pi examples/hk_coloring.lp 2>&1|grep solution|./show color/2
color(belgium,white)
color(denmark,white)
color(france,green)
color(germany,blue)
color(luxembourg,red)
color(netherlands,green)
```


# Rule order: no longer relevant (v0.3.14)

Rules are translated in program order, and every rule line's variables are
enumerated over the constants of the atoms translated SO FAR (the
"universe"). A choice rule whose line comes first in the source used to
iterate over an EMPTY universe: no atoms of its head predicate were created
and every later reference to them saw them as simply false - the choice
rule silently became vacuous, with no error and no warning. Since v0.3.14
the choice rules are emitted AFTER the atom-creating rules (facts, definite
rules, equivalences) in the generated code: rule order does not matter
semantically in ASP, so the reordering is safe, and a choice rule in the
first position now creates its atoms (the regression case
test/cases/run_firstpos.lp follows this order).

Example - the choice rule below used to create nothing and report the
maximum 0; since v0.3.14 it reports the maximum 13 with pick(1), pick(2)
and pick(3) chosen:

    {pick(X) : dom(X)}.
    dom(1). dom(2). dom(3).
    val(1,1). val(2,2). val(3,10).
    #maximize { V,X : pick(X), val(X,V) }.

Recommendation (no longer required, kept as good practice): place facts
before choice rules for readability. The regression cases
test/cases/ok_maximize.lp and test/cases/run_maximize.lp follow this order.
NOTE: the reordering covers dependencies of a choice rule on atom-creating
rules; a choice rule whose CONDITION mentions another choice rule's head is
still not covered (the atoms of the other choice rule do not exist yet when
the first choice rule's comprehension is enumerated).


# Not implemented yet

The aggregates #sum, #max, #min and #count ARE supported in rule bodies and
constraints over numeric terms (e.g. `#sum { X : p(X) }`), since v0.3.
Rule heads with computed aggregate arguments are supported too (since
v0.3.21, cleanly since v0.3.22): `q(S) :- S = #sum{...}.` — the head atom is
keyed by a synthetic ground id, the aggregate value is a named fd variable
constrained by a plain constraint and bound by the main solve, and the
solution prints the head atom with the bound value (e.g. q(30)).
Aggregates over ATOMS are supported too (v0.3.10): the element before the
colon may be a predicate literal, e.g. `q :- #sum { p(X) : dom(X) } >= 1.`
means q holds iff at least one p(X) is true — the element contributes the
atom's 0/1 truth value (so #sum over atoms is a count of the true atoms
among the groundings). Negated elements are supported too (v0.3.12):
`#sum { not p(X) : dom(X) }` counts the instances where p(X) is FALSE —
the element contributes 1 - atom via the runtime's aspic_not. Negation in
the aggregate BODY works as before.
Conditional literals in rule bodies are supported (v0.3.11): `all :- p(X) :
dom(X).` means all holds iff every p(X) with dom(X) holds — the conclusion
must hold for every grounding whose condition holds (each instance is an
implication condition -> conclusion; the conjunction of all instances must
hold). The conclusion's variables are local to the conditional literal and
range over the universe; the condition is comma-separated. Separate the
conditional literal from other body elements with `;` (a following
comma-group becomes part of the condition). The negated form works too
(`s :- not p(X) : dom(X).` — some instance is violated). NOT supported:
conditional elements in head disjunctions (`p(X) : d(X).` as a head) and
head aggregates with the extra literal between tuple and condition
(`#count { X: p(X,Y): X=1..3 } = 1`); condition-local variables in
aggregate conditions (`#count { X : p(A,X) }` — the local A makes aspic
count the (A,X) pairs instead of the distinct X values, so the aggregate
would need existential quantification over the condition locals).
#minimize and #maximize ARE supported (v0.3.7); since v0.3.13 several
directives are allowed and they may be freely MIXED with weak constraints:
all of them unify into ONE signed objective, minimized with
aspic_solve(...,min) — #minimize elements and weak constraints contribute
+w, #maximize elements contribute -w (clingo: a #minimize element IS a
weak constraint :~ body. [w@l,t], a #maximize element IS
:~ body. [-w@l,t] — the weight sign distinguishes them). A pure-#maximize
program keeps the positive maximized objective in ASPIC_OPT (backward
compatible with the single-directive behavior); a mixed program has the
signed combined objective. In an embedded asp block the unified objective
arrives in the block's ASPIC_OPT_N variable.
Weak constraints (`:~ Body. [Weight@Level,Terms].`) ARE supported as a soft
weighted optimum (v0.3.9): every weak constraint contributes its penalty
terms to ONE combined objective, minimized with aspic_solve(...,min); the
level after `@` is parsed (and must be an integer) but is IGNORED — all
levels merge into the single weighted sum, so multi-level lexicographic
optimization is not implemented. The bracket is optional (`:~ Body.` means
weight 1, level 1); the weight may be a constant or a variable grounded by
the body; several weak constraints per program are allowed and their
penalties add up. Mixing weak constraints with #minimize/#maximize in one
program (or one embedded block) is rejected with a diagnostic. In an
embedded asp block the combined penalty arrives in the block's ASPIC_OPT_N
variable.

Everything else in the following list is NOT supported. None of it is
accepted silently: unknown or malformed input is reported as an error
(notparsed, "ASP syntax error!"), so a program either transpiles or stops
with a diagnostic that names the offending line.

- priority levels/weights (`@l`) in #minimize/#maximize; multi-level
  lexicographic weak-constraint optimization (levels are parsed but merged)
- conditional elements in head disjunctions (`p(X) : d(X).` as a head) and
  head aggregates with the extra literal (`#count { X: p(X,Y): X=1..3 } = 1`)
- a #minimize/#maximize whose { ... } set spans several lines (must be on
  one line)
- disjunctive heads (`a ; b :- c.`); the <> comparison operator; strong
  negation (`-p(X)`); conditional literals (`H : B`) outside
  aggregates/cardinality constraints; reals/floats; strings; quoted atoms;
  arithmetic inside AGGREGATE ELEMENTS (N*N) and in some head args
  (quadratic's a*N*N+b*N+c); block comments `/* ... */` (only `%` line
  comments); #if/#ifdef/#include/#program/#external/#heuristic/#project/#script/#base

#show is also not implemented, but it is TOLERATED: the line is ignored and
a `% aspic: WARNING: ...` comment is emitted, and the script "show" (see
above) can be used to filter the printed solutions instead.

# Diagnostics

- a `#` directive other than #const, #minimize, #maximize, #show, #hide
  stops the transpilation with "unsupported ASP directive: <line>"
- a #const value that is unparseable (e.g. a missing `=`; integer AND
  symbol values are accepted since v0.3.23), or an unparseable or
  multi-line #minimize/#maximize each stop with a named diagnostic
- a weak constraint that does not parse (missing bracket, non-integer
  level) stops with "invalid weak constraint (expected :~ Body.
  [Weight@Level,Terms].): <line>"
- constructs that the parser does not know are reported through the
  standard notparsed mechanism; the transpiler never crashes on them
- default negation is recognized as `not ` (space or tab) and as `not(`
  (parenthesized body); `~` is accepted directly

# Tests

test/test_aspic_syntax.sh runs the regression battery: the syntax cases in
test/cases/ (ok_* must parse; err_* must fail with a clean diagnostic and
never crash; run_* are transpiled and executed end-to-end), a parse check
over all examples/*.lp, and an end-to-end run of the embedded-ASP flow:

    bash test/test_aspic_syntax.sh

Exit status 0 iff all tests pass. The battery's run steps invoke picat with
-s 1234567890 - that is the STACK SIZE (not a random seed): a large stack
is needed so that the transpiled and executed programs do not exhaust it
(a tiny stack, e.g. -s 42, makes picat segfault - deterministic, not
random).

test/clingo_examples.py compares aspic's answer sets with the clingo python
module's for every example in the clingo github repository (multi-file
examples are combined: each instance with its sibling encoding). It
requires the clingo python module (pip install clingo) and the clingo
repository cloned to CLINGO_EX (default
../scratch/clingo/clingo/examples/clingo):

    python3 test/clingo_examples.py

The harness's transpile step takes the solver flow from ASPIC_FLOW
(default "run", the sat backend; "cp" selects the cp backend, which
regenerates the runtime with import cp so the solve calls resolve to the
cp module's solver). FDN (and FDN=0, the fdn hook disable) only affect
the cp flows: the fdn hook wraps every solve/1,2 of the cp module, while
the sat module's own solver is not hooked (see exs/fd_native_mt/README.md).

Last verified since v0.3.27, BOTH solver flows: 87 comparable programs -
16 matching, 1 differing (a genuine aspic limitation: consequences/example
uses arithmetic in atom arguments like p(X+1), whose variable aspic
enumerates over the whole universe including the non-numeric constant q, so
the eager aspic_sum(X,1) fails with unresolved_function_call - clingo
grounds X only over the instances of atom(p(X))), 36 not parseable by
aspic (scripting, #include <incmode>, #program, #external, #script, theory
atoms - all correctly rejected with loud errors - this group includes the
planning ENCODING combinations, since encoding.lp uses #program/#external),
0 other errors. The clingo planning instances coins01/comm02/comm03/
comm05/uts01 (pure-fact instances with compound atom arguments) now produce
EXACTLY clingo's models (139/179/239/371/37 true atoms) in both flows. The
itersolve example ({a;b;c}. - a multi-atom variable-free choice rule)
matches since v0.3.15: the choice-rule enumeration path wraps each element
in the set functor, so the atoms become free choice variables instead of
the card's bounds arguments.

# Requirements

- you do have Picat installed (tested with the experimental build 4.0b8)

- the generated programs import the sat2/cp2 lib and `udf`, which live in
  `lib2` one level above this folder: running a converted program needs that
  `lib2` on the module search path, either through the `PICATPATH`
  environment variable (e.g. `PICATPATH=<repo>/lib2 picat t.pi`) or through
  picat's `-path` argument (e.g. `picat -path <repo>/lib2 t.pi`).  The test
  battery (<a href="test/test_aspic_syntax.sh" target="_blank" rel="noopener noreferrer">test/test_aspic_syntax.sh</a>) sets this itself.

- for the optional script "show", one needs to have python3 installed 

- sed needs to be in the path

- cpp (the C preprocessor) needs to be in the path

- so far only tested on Linux 

# Version history

v0.4.0 (the udf rewrite of the generated code):

- the translated programs use the udf machinery (lib2/udf.pi, user-defined
  functions in constraints) instead of the old chains of supplementary
  variables (`ASPIC_OPTCOND1/2/3`, `ASPIC_AGVAL1/2`, hand-rolled `aspic_sum`
  chains, universe-wide enumeration). The generated code is much shorter and
  reads like the source ASP:
  - every objective is ONE posting through the shimmed `'#=`:
    `ASPIC_OPT #= sum([X : X in C1 ++ C2])` (the `#=` operand is passed
    unevaluated to the flattening, so the element lists are concatenated
    with `++` inside one comprehension and the builtin `sum()` folds the
    expanded contributions). The `when(C,V)` primitive contributes V when
    the 0/1 condition C holds, 0 otherwise; an all-negative objective flips
    the direction instead of negating terms; a mixed-sign objective turns
    the -1 terms' `when` into `nwhen` (`nwhen(C,V) = cond(C, 0-V, 0)`) and
    minimizes.
  - aggregate comprehensions enumerate over `aspic_instances(P,N,I)` (the
    binding atom's instances) instead of the whole `universe()`.
  - rule-body aggregates use the minimal two-locals-per-instance chain
    `[W3 : X in ..., WC = <cond>, W3 #= cond(WC, <elem>, 0)]`.
  - the generated program carries no scaffolding predicates and defines no
    shims: it imports the **sat2/cp2 lib** (the lib2 shim libraries, whose
    `'#=` passes its operands unevaluated to `uf_flatten` and delegates
    back to the solver), the runtime (<a href="aspic_runtime_template.pi" target="_blank" rel="noopener noreferrer">aspic_runtime_template.pi</a>) defines
    the udf layer (`import udf.` and the idempotent `aspic_udf_init`
    registering `when/nwhen`), called at the head of every generated
    main/island predicate.  The embedded flow splices
    `import sat2.`/`import cp2.` into the calling module the same way.
- verification: <a href="test/test_aspic_syntax.sh" target="_blank" rel="noopener noreferrer">test/test_aspic_syntax.sh</a> — 88 passed, 0 failed;
  <a href="test/compare_baseline.sh" target="_blank" rel="noopener noreferrer">test/compare_baseline.sh</a> — every shipped example's answers equal the
  unmodified upstream transpiler's (objectives all match; 0 differences);
  <a href="test/speed_baseline.sh" target="_blank" rel="noopener noreferrer">test/speed_baseline.sh</a> — overall run time within 1% of the unmodified
  transpiler (backpack 2.2x faster, the largest queens example ~8% slower).
- harness fixes the rewrite required: the battery's `PICATPATH` now points
  at `<repo>/lib2` (the old `aspic/lib2` never existed), and the awk that
  extracts the generated program from the transpiler's stderr also matches
  `import aspic_runtime.` (v0.4.0 emits it first, before `import sat.`).

v0.3.27:

- several directives on ONE line (clingo allows `#const a=1. #const b=1.` —
  each ends with a period): the asparse's #const handler took everything
  after the first `=` as the value, so the 2nd+ directives on a line were
  swallowed — the quadratic corpus file has four #const on one line and the
  consts b, c, n were never registered, so the arithmetic head arg
  `a*N*N+b*N+c` failed to parse (the const names are only wrapped in
  arithmetic when known). A preprocessing step now splits a line into its
  sub-directives (the `#` pieces, re-prefixed) BEFORE the asparse loop —
  only when EVERY piece is a `#const` directive (a mixed line
  `#const n=4. p(X) :- q(X).` is left untouched) and only after the `%`
  comment is stripped (a comment can mention #const — the listing10 file's
  comment did, and the first version of the splitter turned it into a
  bogus directive). The split lines are then handled by the existing
  #const logic unchanged. Fixes quadratic (p(0,41)..p(10,151) — the
  N*N+41 primes, exactly clingo's model). The pwc corpus: 61 MATCH / 8
  DIFF / 4 errors. The transpiler line that carries the preprocessing
  runs before the comment-stripping loop of the asparse, so the loop's
  own stripping is redundant for split lines but harmless.
- arithmetic head args with known #const names parse (the machinery was
  already in place since v0.3.24 — the blocker for quadratic was purely
  the swallowed directives).

v0.3.26:

- `ne` over symbol values in rule bodies (`X != Y` with X, Y enumerated
  over the universe, e.g. the sibling rule `sibling(X,Y) :- parent(Z,X),
  parent(Z,Y), X!=Y.`): the runtime's aspic_ne had clauses only for the
  aggregate-id resolution and the fd constraint `A#!=B` (vars/numbers) —
  with both sides bound to symbols (the body variables enumerate over the
  universe's constants) neither matched and the conj evaluation died with
  unresolved_function_call. Two clauses were added: the truth is decided
  at call time (1 when the terms differ, 0 when equal). Gotcha: Picat
  function clauses with comma-guards MUST end with the `=>` token —
  `aspic_ne(A,B)=1,atom(A),atom(B),A!=B.` is a syntax error (the parser
  requires `=>` or `?=>` after a guard list; unlike predicate facts, a
  function clause cannot end with a period after guards) — the clauses end
  with `=>true.`. Fixes p3_2_sibling (sibling(carol,dan), sibling(dan,carol)
  — exactly clingo's model) and p5_8_cliques (the clique constraint with
  the inset choice rule). The pwc corpus: 60 MATCH / 8 DIFF / 5 errors.

v0.3.25:

- arithmetic in aggregate elements (`#sum{N*N,N : N=-2..2}.`, the ex_p6_4/
  ex_p6_5 shape): the element grammar accepts the full expression grammar —
  the element term prints verbatim (`ASPIC_AGVAL1= aspic_mul(N,N)`) into
  the AGVAL1 binding inside the aggregate comprehension, where the runtime's
  binary aspic_sum/mul/div helpers resolve it to an fd var (no runtime or
  emitter change). The expression alternative comes FIRST: for an atom
  element it fails cleanly and the atom interpretation is tried next.
  Both programs now transpile and their un-collapsed atoms match clingo
  (ex_p6_4 p(10); ex_p6_5 a(9), e(36)). Known limitation: clingo aggregates
  over the DISTINCT groundings of the element tuple — a single-element
  element list collapses distinct values (`#sum{N*N : N=-2..2}.` = 5, the
  squares of {-2,-1,0,1,2} = {4,1,0}), while aspic's fd chain aggregates
  per binding (= 10) — ex_p6_4's q and ex_p6_5's b/c/dsum differ for that
  reason (the same distinct-value class as ex_p6_1's condition-local
  count); matching it would need a set-of-achieved-values construct the fd
  store has no equivalent of. The pwc corpus: 58 MATCH / 8 DIFF / 7 errors.

v0.3.24:

- comparison heads (clingo `R1=R2 :- body.`, `(A-B)**2 <= 2 :- body.`):
  the rule head may be a comparison (eq/ne/gt/lt/ge/le) — a constraint,
  not an atom; the fholds path asserts the implication body => (the
  comparison) and the comparison head needs no completion (aspic_eq/... are
  never atom map keys, so the pattern never matches and the rule
  contributes nothing to the support). Fixes listing04_seating,
  listing08_number_snake, listing10_magic_squares, seating_count_rewrite.
  Gotcha: the head clause must NOT require the ":-" separator — the rule's
  own ":-" pattern separates the head from the body (requiring it would
  double-consume the separator and the clause would never fire).
- arithmetic arguments with a lowercase #const (e.g. num(R,n+1-R,X), the
  listing10 magic row/column rules): p(t) now tries p(ae) BEFORE p(term) —
  the plain-term interpretation would otherwise swallow `n` as the term and
  the partial parse commits before the arithmetic interpretation is tried.
  The flip broke the variable-free choice sets ({a;b;c}.): p(ae)'s
  p(num) fallback wrapped ANY lowercase identifier as $const, so the
  choice-set element `a` became $const(a) instead of the atom. The p(num)
  fallback is now const-name-aware: only KNOWN #const names (collected
  into the heap map asp_consts before the program parse) are wrapped.
- Corpus: 58 MATCH (was 54), 6 DIFF, 9 errors (was 14). listing15_borda
  moved ERR -> DIFF (it now parses; the posScore head args X*N work, the
  answer differs — a pre-existing class). The syntax suite is 88/88.

v0.3.23:

- clingo arithmetic operators in expressions (fixes 1-4 of the corpus
  diagnosis):
  - `#const c = <symbol>.` is accepted (the value is substituted as a
    term, e.g. `#const c=austin.`) — only integer values were accepted
    before
  - `\` (clingo's MODULO, not integer division: `N\I=0` in the Listing 1
    primes program means N mod I = 0) parses as a prod-level operator and
    maps to the new runtime helper aspic_mod
  - `|A-B|` absolute value parses (the inner expression is a full arith
    expr) and maps to the new runtime helper aspic_abs; at enumeration the
    args are ground so abs computes plainly (fixes the queens diagonal
    constraint, the seating/listing14 referee workload differences)
  - `**` power parses as a right-associative power level (binding tighter
    than * and /) and maps to the new runtime helper aspic_pow (fixes
    p(2**N,2**(N+1)) and the number snake/listing08 distance rule)
  - the completion's support for a head whose args are ALL computed
    expressions (e.g. p(2**N,2**(N+1))) now gets its own iterators for the
    rule's variables (the atom pattern binds only the result names ARANGEk,
    so the support's variables were unbound before)
  - the Listing 1 atom prime/1 clashes with Picat's built-in predicate
    prime/1 (predicate_used_as_function); the corpus copy is renamed
    prime -> primenum by make_aspic_copies.sh (the same mechanism as the
    in -> inset and d -> dsum renames)
- Corpus after the fixes: 54 MATCH (was 49), 5 DIFF, 14 errors (was 21).
  The syntax suite is 88/88 (the non-integer #const case is now a valid
  case, the genuinely invalid `#const n.` is a new error case).

v0.3.22:

- Aggregators WITHOUT any solve before the main solve (the v0.3.21
  intermediate solve is removed): a rule head with a computed argument
  (q(S) :- S = #sum{...}.) is keyed by a synthetic ground id
  (aspic_aggr_<n>) in place of the computed argument, so the atom's map key
  is ground; the aggregate value is a named fd variable (ASPIC_AGVARn)
  declared with a wide symmetric domain (-100000..100000, so negative sums
  work; note X::-5..5 without a space is a syntax error, the emitted domain
  has a space) and constrained by a PLAIN constraint (ASPIC_AGVARn =
  aspic_sum([...]), the flattened linear sum each element weighed by its
  atom's truth) emitted before the rule. The main solve labels the
  aggregate variables together with the atom variables (hoistaggs registers
  each id -> fd variable in the seed-scoped map aspic_m(aspic_aggrvars);
  aspic_solve_gen/aspic_solve_sub append the map's values to the solve
  list), and the solution report prints the head atom with the bound value
  (aspic_showaggr rebuilds the head atom from the atom map key and the side
  map). The synthetic ids appearing in EXPRESSION positions (comparisons
  and arithmetic over the aggregate value in rule bodies, e.g.
  q :- #sum{...} >= 1.) are resolved to their fd variables at runtime
  (aspic_aggrval plus one resolution clause per arithmetic/relational
  helper in aspic_runtime_template.pi; clause contiguity kept). The
  synthetic ids are excluded from the enumeration universe (universe0
  filters them - they are internal artifacts, not ASP ground terms; the
  aggregate comprehension would otherwise iterate them and fail with
  invalid_constraint_exp on the non-numeric id). Verified: p6_6_total
  produces total(8), sum_tuples q(3),r(30), ex_p6_1 q(3),r(3), the
  run_aggregate_* cases are green again. The extracted pwc corpus is 49
  MATCH (was 46), 3 DIFFERING (ancestor's circular support, ex_p6_1's
  condition-local variable #count{X : p(A,X)} counts the (A,X) pairs
  instead of the distinct X values - the condition locals would need
  existential quantification, clingo says s(2), aspic says s(3)),
  p6_8_howmany's count-0 atoms), 21 errors. No regressions: the syntax
  suite is 87/87 and the clingo comparison is unchanged (16 matching,
  1 differing, 36 not parseable, 0 other errors).

- aspic_gen.pi synced (the "full copy" contract was broken since v0.3.21):
  hoistaggs, the replacesetmini aspic_agval and condlit clauses, the
  hoistaggs emission form, the completion's support alternative 1 for
  bindsub-form bodies (if(functor(B2,$aspic_eq,2)) then BODY=1), the
  completion's institer enumeration, aggregates over atoms in p(nv,...)
  and the conditional-literal parse clause p(logic,...,":"++...).
  aspic_solve_sub includes the aggregate variables in the solve list like
  aspic_solve_gen.

v0.3.21:

- Aggregators fixed for the sat flow: Picat's fd constraints cannot contain
  the max/min/count calls (the constraint store rejects them with
  invalid_constraint_exp), so the runtime's aggregate functions now compute
  the value into a plain var first and bind the fd variable to it
  (aspic_max/aspic_min/aspic_count in aspic_runtime_template.pi); the count
  is the sum of the comprehension's 0/1 entries via the fd constraint chain
  of aspic_sum, since Picat's sum/1 rejects fd variables with
  number_expected. The count aggregates 1 per true condition now (the
  elements can be non-numeric symbols, which the fd constraint store
  rejects). Rule heads with aggregate arguments (q(S) :- S = #sum{...}.)
  hoist the aggregate call into an intermediate variable and label it with
  solve before the atom's map key is created (the new hoistaggs helper in
  both parsers), because the sat flow's constraint store does not propagate
  eagerly and the heap map rejects keys containing unbound fd variables.
  The intermediate-variable emission skips the empty lines and labels
  (Picat's println with an empty string prints [] and the empty solve list
  broke the choice rules). Fixed a regression this introduced in the choice
  rules with integrity constraints (constraint_p1: 1 {p(1..3)} 2. :- p(1).
  now produces p(2),p(3) again). Verified: the extracted pwc corpus is 46
  MATCH (was 44), 6 DIFFERING (ancestor's circular support, choice_no_bounds
  and p6_2_bounded_choice's unbounded/bounded choice, listing12_subset_sum's
  optimization, p6_8_howmany's count-0 atoms), 21 errors (was 29). No
  regressions: the syntax suite is 87/87 and the clingo comparison is
  unchanged (16 matching, 1 differing, 36 not parseable, 0 other errors).

v0.3.20:

- Enumeration-domain resolution chain for rule-body variables: a variable
  with no explicit range no longer falls back to the whole universe - the
  comprehension now enumerates over the INSTANCES OF THE FIRST BODY ATOM
  THAT BINDS IT (a new runtime helper aspic_instances(P,N,I) returns the
  I-th arguments of the atoms of P/N in the atom map - the atoms mentioned
  so far, a sound superset of the true instances, since an atom is
  mentioned for every domain binding of every rule that uses it; the fd
  constraints filter exactly). Both the rule-body comprehensions and the
  completion's support iterations use the new source (new helpers
  bodyatominst/institer/aspicfunctor in both parsers). This tightens the
  domains for rules whose variables would otherwise range over the whole
  universe including non-numeric constants - the pwc corpus goes from 41
  to 43 MATCH. Additionally, rules of the binding shape h(S) :- S = expr.
  (e.g. q(S) :- S = #sum{...}.) no longer enumerate the head variable at
  all: bindsub (both parsers) substitutes the expression into the head
  atom (the fd constraint propagates into the atom's map key - the
  aggregate's possible values are not constants and the universe fallback
  would miss them).

v0.3.19:

- Choice-rule enumeration with variables ({p(X);q(X)} form): the
  cardobj+enum parse path wrapped each alternative in aspic_var([<atom>]) -
  the list key never matched the runtime atom map, so the choice created no
  atoms and the cardinality constraint counted fresh 0/1 variables instead
  (partition_n came out empty). replaceset (both parsers) now recognizes the
  enumeration form (every set element an aspic_var wrapper around a list)
  and emits the FLAT list of the atom functions as the card's element list
  (one element per alternative, no conjunctive wrapper) - constants keep the
  aspic_var wrapper (no transpiler-generated function exists for them),
  atoms with arguments become the atom function calls. getaspcompletionhead
  (both parsers) now unwraps the enumeration form: the completion head is
  the ATOM itself (previously the list wrapper's =.. decomposition produced
  a junk atom) and the other alternatives are NOT in the support (they are
  alternatives, not conditions). Verified: partition_n produces a valid
  model (p(1),p(2) for n=2). No regressions: the syntax suite is 87/87, the
  clingo comparison is unchanged (16 matching, 1 differing, 36 not
  parseable, 0 other errors) and the extracted pwc corpus goes from 39 to
  41 MATCH.

v0.3.18:

- Domain inference for variables whose domain comes from an arithmetic
  comparison: getvars (both parsers) now shifts an interval that belongs to
  an arithmetic term onto the variable (N+1=1..11 gives N in 0..10; C-N in
  [A,B] gives N in [C-B,C-A]) and divides an interval by a positive
  constant multiplied with the variable (N=2*M with N in [A,B] gives M in
  [ceil(A/C),floor(B/C)]) - the original range pair is kept so that
  variable stays enumerated, and the fd constraints filter exactly, so the
  added domains are sound supersets. A multiplication by a constant in one
  conjunct now also inherits the interval of the same variable from a
  sibling conjunct (N=1..4, N=2*M gives M in 1..2), via a new conj-level
  getvars clause that attaches the derived domain to the variable's $var
  wrapper before the walk (muldom/sibrange helpers). Fixes the polynomial
  with a shifted interval (P(N,N*N+N+41) :- N+1=1..11 - the full 11-atom
  table, exactly clingo's model) and the even-numbers program (p(M,N) :-
  N=1..4, N=2*M - p(1,2) p(2,4), exactly clingo's model). No regressions:
  the syntax suite is 87/87 and the clingo comparison is unchanged (16
  matching, 1 differing, 36 not parseable, 0 other errors).

v0.3.17:

- The compound-argument collapse is fully fixed: the argument-only symbols
  (the functors that never appear as a rule or fact head) now get functions
  that return the QUOTED TERM (Name(X1,..)=$Name(X1,..)) instead of an fd
  variable, so a compound atom argument in a fact head evaluates to the term
  and the enclosing atom's map key is the whole compound term - combined with
  the v0.3.16 atom-position filter this replaces both failure modes (the
  nested-fd-variable collapse and the Undefined procedure). The Clark
  completion's head-argument enumeration compares compound head arguments as
  TERMS now (a new aspic_eq fallback: the equation holds when the terms are
  equal, 0 otherwise - previously an unresolved function call). The clingo
  planning instances coins01/comm02/comm03/comm05/uts01 (pure-fact instances
  with compound atom arguments) now produce EXACTLY clingo's models
  (139/179/239/371/37 true atoms) in both solver flows. The clingo
  comparison is 16 matching, 1 differing (consequences/example, whose
  arithmetic atom arguments p(X+1) enumerate the rule variable over the
  whole universe including the non-numeric constant q - a separate
  limitation), 36 not parseable, 0 other errors. 87 checks pass.

v0.3.16:

- The fd-variable functions are emitted only for functors in atom position:
  the parse recorded EVERY functor symbol (predicate head or
  compound-argument symbol alike) in the aspic_atoms map and the function
  emission gave an fd-variable function to every recorded functor with
  arity >= 1, so argument-only symbols like cpa_collect/3 or lit/2 (which
  never appear as a rule or fact head) also became defined functions;
  evaluating the fact head action(cpa_collect(cpa_c0,cpa_f0,cpa_p0)) then
  evaluated the compound argument cpa_collect(...) as a function call in
  argument position, which created a NESTED fd variable for the argument
  and made the action atom's map key contain that variable - the key
  degenerated to action(0) when the solver bound the nested variable, and
  the model lost all real compound-argument atoms (the clingo planning
  instances coins01/comm02/comm03/comm05 came out with 12-14 collapsed
  atoms instead of 139-371 true facts). collectpredfunctors now walks the
  parsed rule AST and collects the functors that occur in atom position
  into the new asp_predfunctors heap map; the function emission is
  filtered by it. Implemented in both parsers. 87 checks pass.

v0.3.15:

- The multi-atom variable-free choice rule ({a;b;c}.) is fixed: the
  choice-rule enumeration path (cardobj delegating to the semicolon enum)
  wrapped the element list in the options functor TWICE (the enum clause
  wraps, the cardobj clause wrapped again) with the elements parsed as
  plain atoms, and the emitted call was aspic_card(a,b,c) - the atoms
  became the cardinality's bounds arguments, which the 3-arg runtime
  clause rejects, so the whole program failed silently with no models
  (the clingo example itersolve/program.lp differed). The cardobj+enum
  clause now unwraps the enum's list and builds ONE set functor over the
  elements, each wrapped in the atom-variable functor - the emitted call
  is aspic_card([aspic_var(a),aspic_var(b),aspic_var(c)]), the atoms
  become free choice variables, and the choice semantics are verified in
  all directions ({a;b;c}. gives the empty first model, a choice atom
  forced by a fact holds, and a rule conditioned on a choice atom derives
  its conclusion). Implemented in both parsers. 86 checks pass; the
  clingo comparison is 11 matching, 2 differing.

v0.3.14:

- The first-position choice rule limitation is solved: the choice rules
  (head cardinality rules) are now emitted AFTER the atom-creating rules
  (facts, definite rules, equivalences) in the generated code, so their
  comprehensions enumerate over the universe accumulated by those rules
  instead of the empty universe they saw when their line came first in the
  source. Rule order does not matter semantically in ASP, so the
  reordering is safe. translate_rules gained the phase filter (phase 1:
  atom-creating rules, phase 11: choice rules, phase 2: constraints) and
  main2/aspic_gen emit the three passes with learning still on for phases
  1 and 11. Implemented in both parsers (aspic_transpiler.pi and the
  aspic_gen.pi copy). The README's rule-order section is updated (the
  order is no longer relevant; a choice rule whose condition mentions
  another choice rule's head is still not covered). New test:
  run_firstpos.lp (the choice rule first, the maximum 13 verified). 85
  checks pass.

v0.3.13:

- Weak constraints and #minimize/#maximize directives unify into ONE signed
  objective: #minimize elements and weak constraints contribute +w,
  #maximize elements contribute -w (clingo: a #minimize element IS a weak
  constraint :~ body. [w@l,t], a #maximize element IS :~ body. [-w@l,t] -
  the weight sign distinguishes them). The two restrictions are lifted:
  several #minimize/#maximize directives per program are allowed, and they
  may be freely mixed with weak constraints - all their penalties sum into
  one ASPIC_OPT objective, minimized (aspic_solve(...,min)). Backward
  compatible: an all-positive objective (only #minimize and weak) keeps
  Dir=min with the plain joined objective; an all-negative objective (only
  #maximize directives) keeps the positive maximized objective in ASPIC_OPT
  (aspic_solve(...,max), aspic_solve_dir(max) for embedded blocks) - the
  existing fixtures are unchanged. A mixed-sign objective is the signed
  join in program order, with a space before each sign (the picat
  tokenizer rejects the sequence #=- with the minus directly after the =,
  while #= -sum(...) is fine). Implemented in both parsers
  (aspic_transpiler.pi and the aspic_gen.pi copy): one Terms accumulator of
  (Sign,SumString) pairs replaces the separate Mini string and Weak list;
  the duplicate and mixing diagnostics are removed. New tests:
  run_mixed_minmax.lp (#maximize + #minimize, the unified objective
  optimization(-13): q costs 1 so it is left out, the picks are maximized),
  run_weak_max_mix.lp (:~ + #maximize, optimization(-13)), 
  ok_multiple_minimize.lp (two #minimize directives, parse); the former
  err_weak_mixed.lp, err_weak_mixed2.lp, err_duplicate_minimize.lp,
  err_dup_min_max.lp became valid programs. 85 checks pass.

v0.3.12:
- Negated aggregate elements are supported: `#sum { not p(X) : dom(X) }`
  counts the instances where p(X) is FALSE - the element contributes
  1 - atom via the runtime's aspic_not, so the aggregate sums 1 for every
  grounding whose condition holds and whose atom is false. Previously such
  aggregates stopped with notparsed. Implemented with a new nva grammar
  clause (~atom, then the atom) producing an \$aspic_not-wrapped element,
  in both parsers (aspic_transpiler.pi and the aspic_gen.pi copy); the
  translation needed no change (the element lands in the generated
  ASPIC_AGVAL1= expression, which evaluates to 1 - atom). Semantics
  verified both ways: with :- not q. forcing q, the model contains q and
  not all p chosen (at least one p is false); with p(1),p(2) facts, q does
  not hold. New tests: run_aggregate_neg.lp, run_aggregate_neg_all.lp; the
  former err_aggregate_neg.lp became the run cases. 86 checks pass.

v0.3.11:

- Conditional literals in rule bodies are supported: `all :- p(X) : dom(X).`
  means all holds iff every p(X) with dom(X) holds (each instance is an
  implication condition -> conclusion; the conjunction of all instances must
  hold - clingo's universal reading of body conditional literals). The
  conclusion's variables are local to the conditional literal and range over
  the universe inside the generated comprehension; the negated form works
  (s :- not p(X) : dom(X). - some instance is violated). Implemented with a
  p(logic) grammar clause producing a \$condlit AST term and a
  replacesetmini clause translating it to a conjunction comprehension with
  cond(condition,conclusion,1) per instance (1 when the condition is false -
  vacuously true), combined with aspic_conj (#/\); getvars/getdetvars stop
  at \$condlit so the local variables do not become rule instances. Both
  parsers (aspic_transpiler.pi and the aspic_gen.pi copy).
- FIXED a significant pre-existing bug found while verifying: the Clark
  completion in the LP flow read the raw map names
  (get_heap_map(aspic_atoms)) instead of the seed-scoped
  (get_heap_map(aspic_m(aspic_atoms))) ones the atoms actually live in, so
  the ENTIRE completion was dead code - it never fired for any construct.
  With the fix the completion fires and gives clingo-like supportedness:
  atoms that appear only in bodies and are defined by no rule are now false
  (previously they were free fd variables defaulting to true with rand).
  All 80 existing checks still pass with the completion alive.
- New tests: ok_condlit.lp (parse), run_condlit.lp (the universal forces all
  three p via :- not all.), run_condlit_neg.lp (the negated form: s holds,
  the instance X=2 is violated), run_condlit_unsat.lp (UNSAT when p(2) is
  forbidden). The completion was then verified for the EMBEDDED flow too
  (run_emb_comp.pi: s = 0, p(2) = 0 forced false by the completion, q = 1 -
  the rule direction works), and the first-position choice rule behavior
  re-checked with the completion alive: the README example still reports
  maximization(0) - unchanged (the choice atoms are never created during
  translation, so the completion cannot fire for them); a duplicate choice
  rule later in the program does create them (the same program with a
  second {pick(X) : dom(X)} line reports the maximum 13). 85 checks pass.

v0.3.10:

- Aggregates over atoms are supported: the element before the colon in
  #sum/#count/#max/#min may now be a predicate literal, e.g.
  `q :- #sum { p(X) : dom(X) } >= 1.` - the element contributes the atom's
  0/1 truth value (a sum over atoms is a count of the true atoms among the
  groundings). Previously such aggregates stopped with notparsed (the
  element grammar only accepted numbers, variables and parenthesized
  arithmetic). Implemented with a new element parser nva in both parsers
  (aspic_transpiler.pi and the aspic_gen.pi copy) that tries the atom
  interpretation FIRST - the numeric parser has a fallback that would
  otherwise swallow a lowercase identifier as a #const reference before
  the atom branch is reached - and used only for the aggregate valset, so
  the cardinality bounds and the #minimize elements are unchanged. The
  translation needed no change: the element lands in the generated
  ASPIC_AGVAL1= expression, which evaluates to the atom's fd value via the
  transpiler-generated atom function (or aspic_var for a ground atom).
  Semantics verified both ways: with :- not q. the model contains q and at
  least one p; with :- q. it contains neither. New tests: ok_aggregate_atoms.lp,
  run_aggregate_atoms.lp, err_aggregate_neg.lp (negated elements stay an
  error); the former err_aggregate_atoms.lp became the ok/run cases. 79
  checks pass.

v0.3.9:

- Weak constraints (`:~ Body. [Weight@Level,Terms].`) are supported as a
  soft weighted optimum: every weak constraint contributes its penalty
  terms (weight x grounding) to ONE combined objective ASPIC_OPT, minimized
  with aspic_solve(...,min) - the same encoding as #minimize, but with any
  number of directives allowed and their penalties summed. The level after
  `@` must be an integer but is ignored (all levels merge into the single
  weighted sum; lexicographic per-level optimization is not implemented).
  The bracket is optional (weight 1, level 1 by default); the weight may be
  a constant or a variable grounded by the body; default negation in the
  weak body works (the same not-hack as in rule bodies). Mixing weak
  constraints with #minimize/#maximize in one program or block is rejected
  with a diagnostic. Implemented in both parsers (aspic_transpiler.pi and
  the aspic_gen.pi copy); the runtime is unchanged (the existing min path
  is reused). New tests: ok_weak.lp, ok_weak_multi.lp, ok_weak_not.lp,
  err_weak_mixed.lp, err_weak_mixed2.lp, err_weak_invalid.lp, run_weak.lp
  (soft weighted optimum 2 on the forced-pick weighted example),
  run_emb_weak.pi (embedded block, optimum 1). The former error case
  err_weak_constraint.lp became the ok_weak.lp case. 77 checks pass.

v0.3.8:

- aspic_prep numbers the asp blocks from 1, matching the picasp flow
  (previously 0-based): the Nth block is `aspic_N(ASPIC_OPT_N)` in both
  flows. The shipped example asp_embedded_in_picat.pi, written for
  picasp's ASPIC_OPT_1, now also runs through aspic_prep (it previously
  failed there with free_var_not_allowed, because the spliced block bound
  ASPIC_OPT_0 while the example referenced ASPIC_OPT_1 - a variable in no
  constraint). The block-numbering contract is documented in the
  Pure-Picat embedded-ASP flow section.

v0.3.7:

- #maximize is supported (it was previously reported as an error, and
  before that silently ignored): `#maximize { Weight,Terms : Body }.` on
  one line, one optimization directive per program. The generated LP-flow
  program solves with $max and reports $maximization(<value>); in an
  embedded asp block the generated predicate emits aspic_solve_dir(max) so
  aspic_solve_sub maximizes the block's ASPIC_OPT_N objective.
- #minimize regression: unchanged semantics ($min, $optimization(<value>)).

v0.3.6:

- Unknown # directives (#maximize, #include, #heuristic, ...) are now
  reported as errors instead of being silently ignored (previously
  #maximize was silently dropped and the program solved WITHOUT the
  objective). #show/#hide are tolerated, ignored with a warning comment;
  the show script remains the workaround.
- Only one #minimize was allowed in this version; duplicates were reported.
  Several directives (and mixing with weak constraints) are allowed since
  v0.3.13. #const values must be integers; violations are reported with a
  clear error.
- Default negation "not(" (parenthesized body) and "not" followed by a tab
  are now recognized; previously "not(q)" was silently read as the positive
  atom not(q) with wrong semantics. Parenthesized body expressions
  (`~(X)`, `(p;q),r`) are supported.
- Constructs that used to crash the transpiler (bare "-" terms, e.g. the
  strong negation -p(X); non-integer #const values; multi-line #minimize)
  now give clean syntax errors instead of aborting mid-transpile.
- Tab and CR characters in whitespace-only lines and CRLF line endings no
  longer break the parse.
- Regression tests: test/test_aspic_syntax.sh.

v0.3.5:

- Support for adding ASP facts with embedded picat, e.g. for adding info transformed from input files.

v0.3.4:

- Acceleration of the grounding at the expense of the readibility of the
  generated Picat code.

v0.3.3:

- Friendlier value display for the fd variables 

- Picat embedded code can be used in facts as well

- New examples: towers of Hanoi, global constraints using embedded Picat
  code.


v0.3.2:

- Fixes: proper handling of table-like facts e.g. p(1,2;3,8) ; added missing
  aggregators; turned off the debug info

v0.3.1:

- Faster parsing of ASP code

v0.3:

- Aggregators (#min #max #sum #count) are permitted in constraints

v0.2:

- Initial optimization support addded (#minimize)

- One can choose between sat (default) and cp

- It is possible now to call aspic with multiple ASP source files
