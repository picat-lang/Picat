# webasm/Makefile -- build a browser-runnable (wasm32) Picat with emscripten.
#
# This build is deliberately unmingled with the rest of the tree:
#   1. the C sources are COPIED into build/stage/,
#   2. patches from patches/*.patch (lexicographic order) are applied
#      to that copy only -- the tree under emu/ is never modified,
#   3. emcc compiles the staged copy into dist/picat.js + picat.wasm.
#
# Usage:
#   make            # build dist/picat.js + dist/picat.wasm
#   make serve      # serve dist/ on http://localhost:8000
#   make clean
#
# Prerequisites: an emsdk installation (EMSDK, default ~/emsdk) and
# the precompiled runtime libraries in ../lib2 (as produced by the
# normal native build).

EMSDK ?= $(HOME)/emsdk

ifeq ($(wildcard $(EMSDK)/upstream/emscripten/emcc),)
$(error emcc not found under $(EMSDK); install emsdk and run: emsdk install latest; emsdk activate latest)
endif
EMCC  := $(EMSDK)/upstream/emscripten/emcc
EMCXX  := $(EMSDK)/upstream/emscripten/em++

EMU     := ../emu
LIB2    := ../lib2
BUILDDIR:= build
STAGE   := $(BUILDDIR)/stage
DIST    := dist

# Build stamp embedded into dist/index.html (top-right of the terminal
# title bar): the 12-char git short sha of HEAD when this dist/ is
# built, with '+' appended if the tree is dirty at build time --
# identifies a deployed dist/ against the git history.  "unknown"
# when the checkout is not a git repo.
# The id itself lives in $(GIT_STAMP): a build after the next commit
# would otherwise relink nothing, so the file is regenerated whenever
# HEAD changes and dist/picat.js depends on it.  '+': live dirty-tree
# check, evaluated at link time, never part of the stamp.
# The base Picat version (e.g. 4.0b20) is grepped from ../emu/main.c
# (the single source of truth for the version strings) and appended to
# the badge after a middle dot, so a base bump propagates to the page
# without a manual edit here; the badge shows "<sha>+ · <base>".
GIT_STAMP := $(BUILDDIR)/gitstamp
BASE_VER  = $(shell grep -oE 'based on Picat [0-9a-z.]+' ../emu/main.c 2>/dev/null | head -1 | cut -d' ' -f4)
BUILD_ID  = $(shell cat $(GIT_STAMP) 2>/dev/null || echo unknown)$(if $(shell git -C .. status --porcelain 2>/dev/null | head -c1),+)$(if $(BASE_VER), · $(BASE_VER),)
.DEFAULT_GOAL := all

$(GIT_STAMP): FORCE
	git -C .. rev-parse --short=12 HEAD 2>/dev/null > .gitstamp.tmp || echo unknown > .gitstamp.tmp
	@if cmp -s .gitstamp.tmp $@ 2>/dev/null; then rm -f .gitstamp.tmp; \
	else rm -f $@ && mv .gitstamp.tmp $@; echo "build stamp: $$(cat $@)"; fi

.PHONY: FORCE

# Compile exactly the object list of the native build (emu/common.mak),
# minus the pieces that cannot run in a browser:
#   thread.c, satext.c, sapi.c, satshim.c : pthreads / fork-exec external
#                                           solver support.  SAT itself is
#                                           still IN: -DSAT is passed, and
#                                           the satext symbols that
#                                           kissat_picat.c references are
#                                           stubbed in browser_stub.c
#                                           (external solvers stay off)
#   glpk_bp.c scip_picat.c qc.c maple_interface.cpp : LP back-ends and
#   kissat24_picat.c sat_bp.c plc_java.c            : not in the
#                                                      standard build at all
#   jmp_table.c assert.c expand.c load_inst.c temp.c : helpers that are
#                                                      (or unused) in the
#                                                      native build
CORE_O := dis init init_sym loader inst_inf main toam unify file domain \
          cfd float1 arith token global builtins mic numbervars cpreds \
          univ assert_bp findall clause delay clpfd clpfd_libs event \
          toamprofile kapi getline helpline table gcstack gcheap gcqueue \
          debug par parvm expand_bp bigint picat_utilities kissat_picat \
          espresso_bp err_hook
# the native KISSAT_OBJ (emu/common.mak): kis_<name>.o <- kissat/src/<name>.c
KISSAT_O := kis_allocate.o kis_analyze.o kis_ands.o kis_application.o \
            kis_arena.o kis_assign.o kis_autarky.o kis_averages.o \
            kis_backtrack.o kis_backward.o kis_build.o kis_bump.o \
            kis_check.o kis_clause.o kis_clueue.o kis_collect.o \
            kis_colors.o kis_compact.o kis_config.o kis_decide.o \
            kis_deduce.o kis_dense.o kis_dominate.o kis_dump.o \
            kis_eliminate.o kis_equivalences.o kis_error.o kis_extend.o \
            kis_failed.o kis_file.o kis_flags.o kis_format.o \
            kis_forward.o kis_frames.o kis_gates.o kis_handle.o \
            kis_heap.o kis_ifthenelse.o kis_import.o kis_internal.o \
            kis_learn.o kis_limits.o kis_logging.o kis_main.o \
            kis_minimize.o kis_mode.o kis_options.o kis_parse.o \
            kis_phases.o kis_print.o kis_probe.o kis_profile.o \
            kis_promote.o kis_proof.o kis_propdense.o kis_prophyper.o \
            kis_proprobe.o kis_propsearch.o kis_queue.o kis_reduce.o \
            kis_reluctant.o kis_rephase.o kis_report.o kis_resize.o \
            kis_resolve.o kis_resources.o kis_restart.o kis_search.o \
            kis_smooth.o kis_sort.o kis_stack.o kis_statistics.o \
            kis_strengthen.o kis_substitute.o kis_terminate.o \
            kis_ternary.o kis_trail.o kis_transitive.o kis_utilities.o \
            kis_vector.o kis_vivify.o kis_walk.o kis_watch.o \
            kis_weaken.o kis_witness.o kis_xors.o
CORE_C := $(addprefix $(EMU)/,$(addsuffix .c,$(CORE_O)))
# kis_<name>.o comes from kissat/src/<name>.c (as in emu/common.mak):
KISSAT_SRC := $(addprefix $(EMU)/kissat/src/,$(KISSAT_O:kis_%.o=%.c))
STAGE_K_O  := $(addprefix $(STAGE)/kissat/,$(KISSAT_O))
STAGE_K_C  := $(KISSAT_SRC:$(EMU)/kissat/src/%.c=$(STAGE)/kissat/src/%.c)

FANN_C := $(EMU)/fann/src/fann.c $(EMU)/fann/src/fann_cascade.c \
          $(EMU)/fann/src/fann_error.c $(EMU)/fann/src/fann_io.c \
          $(EMU)/fann/src/fann_train.c $(EMU)/fann/src/fann_train_data.c
FANN_CPP := $(EMU)/fann/fann_interface.cpp
ESP_C  := $(wildcard $(EMU)/espresso/*.c)

STAGE_C  := $(CORE_C:$(EMU)/%=$(STAGE)/%)
STAGE_E  := $(ESP_C:$(EMU)/%=$(STAGE)/%)
STAGE_F  := $(FANN_C:$(EMU)/%=$(STAGE)/%)
FANN_CPP_O := $(STAGE)/fann/fann_interface.o

# -DSAT: the SAT built-ins register themselves (cpreds.c Cboot) and the
# built-in kissat solver links in; the satext (fork/exec) layer is
# stubbed out in browser_stub.c.
CFLAGS := -O2 -DGC -DGCC -DPICAT -DSAT -Dunix -DPOSIX -DFANN_NO_DLL -DFANN \
          -DERRHOOK \
          -DPICAT_BUILD_COMMIT="\"$$(cat $(GIT_STAMP) 2>/dev/null || echo unknown)\"" \
          -DPICAT_BUILD_DATE='"$(shell date +%Y/%m/%d)"' \
          -I$(STAGE) -I$(STAGE)/espresso -I$(STAGE)/fann/src/include
# the build commit is read with a shell substitution AT RECIPE TIME, not
# with $(shell) at parse time: parse time is BEFORE the $(GIT_STAMP) rule
# regenerates the stamp file, so the compiled-in commit would always lag
# one build behind HEAD.  The double-quote+backslash quoting lets the
# shell evaluate the substitution while still passing C string quotes
# (single quotes would block the substitution entirely).
# glibc drags UINT_MAX/INT_MIN in implicitly (kissat's headers use them
# without including <stdint.h>/<limits.h>); force the sysroot limits.h
# by ABSOLUTE path, since a bare -include limits.h would resolve to
# kissat's own limits.h through the -I search path.
SYSROOT_INC := $(abspath $(dir $(EMCC))/cache/sysroot/include)
KISSAT_FLAGS := -O2 -include $(SYSROOT_INC)/limits.h -DNEMBEDDED -DNDEBUG \
                -DNMETRICS -DQUIET -DNSTATISTICS -DNPROOFS \
                -I$(STAGE)/kissat/src

GLUE_O := $(STAGE)/browser_stub.o

# The packed examples in examples/ that read data files do so with
# relative names; the wasm CWD is "/", so the data files are preloaded
# at the filesystem root (no program changes needed).
DATA_SRC := \
  ../exs/euler/names.txt ../exs/euler/words.txt ../exs/euler/triangle.txt \
  ../exs/euler/base_exp.txt \
  ../exs/nn/xor/xor.data ../exs/nn/xor/xor.net \
  ../exs/nn/lang_classify/english1.txt ../exs/nn/lang_classify/english2.txt \
  ../exs/nn/lang_classify/english3.txt ../exs/nn/lang_classify/french1.txt \
  ../exs/nn/lang_classify/french2.txt ../exs/nn/lang_classify/french3.txt \
  ../exs/nn/lang_classify/spanish1.txt ../exs/nn/lang_classify/spanish2.txt \
  ../exs/nn/lang_classify/spanish3.txt ../exs/nn/lang_classify/frequencies.data \
  ../exs/nn/scaling/scaling.data ../exs/nn/scaling/scaling.net \
  ../exs/nn/spam_detector/Train.txt ../exs/nn/spam_detector/TestX.csv \
  ../exs/nn/spam_detector/spam.net \
  ../exs/nn/author_classify/chesterton1.txt ../exs/nn/author_classify/chesterton2.txt \
  ../exs/nn/author_classify/chesterton3.txt ../exs/nn/author_classify/melville1.txt \
  ../exs/nn/author_classify/melville2.txt ../exs/nn/author_classify/melville3.txt \
  ../exs/nn/author_classify/processed_chesterton1.txt \
  ../exs/nn/author_classify/processed_chesterton2.txt \
  ../exs/nn/author_classify/processed_chesterton3.txt \
  ../exs/nn/author_classify/processed_melville1.txt \
  ../exs/nn/author_classify/processed_melville2.txt \
  ../exs/nn/author_classify/processed_melville3.txt
DATA_PRELOADS := $(foreach s,$(DATA_SRC),--preload-file $(s)@/$(notdir $(s)))

# The aspic (embedded ASP) tools land at the filesystem root: the
# browser's two-stage flow runs stage 1 as a wrapper module that
# imports aspic_prep (which imports aspic_gen), both compiled from
# source at runtime, and the runtime produced from the template is
# imported by the stage-2 program.  All of them must be in the wasm
# CWD "/": this build searches module sources in the CWD and in the
# importing module's directory (not in /lib2).
ASPICTOOLS := ../aspic/aspic_prep.pi ../aspic/aspic_gen.pi \
              ../aspic/aspic_runtime_template.pi
ASPIC_PRELOADS := \
  --preload-file ../aspic/aspic_prep.pi@/aspic_prep.pi \
  --preload-file ../aspic/aspic_gen.pi@/aspic_gen.pi \
  --preload-file ../aspic/aspic_runtime_template.pi@/aspic_runtime_template.pi

UDF_PRELOADS := \
  --preload-file ../lib2/udf.pi@/udf.pi \
  --preload-file ../lib2/udf_ops.pi@/udf_ops.pi

# fp (lib2/fp.pi, function values / lambdas / composition), for the
# x_functional_prog.pi example.  Lands at the filesystem root like the
# udf files: the wasm CWD is where the example's  import fp.  looks.
FP_PRELOADS := \
  --preload-file ../lib2/fp.pi@/fp.pi

# the file preloads (besides the lib2 directory):  they are link
# dependencies, so editing one of them refreshes dist/picat.data
LIB_PRELOAD_FILES := ../lib2/udf.pi ../lib2/udf_ops.pi ../lib2/fp.pi \
                     ../lib2/cp2.pi ../lib/common_constr.pi \
                     ../lib/cp_sat_mip_smt.pi ../lib/global_reif.pi \
                     ../lib/global_reif_graph.pi ../lib2/sat2.pi \
                     ../lib2/dom_web.pi

# the pure-Picat lib2 modules that wasm code may import (jsonx, bits):
# they land at the filesystem root like the udf/fp files, because the
# wasm loader finds module sources in the CWD and next to the importing
# module, not in /lib2.  The native-only modules (so, sock, proc,
# timex, logx) are NOT preloaded: importing them from wasm code fails
# at runtime (no generic.c in the wasm build).
JSONX_PRELOADS := \
  --preload-file ../lib2/jsonx.pi@/jsonx.pi \
  --preload-file ../lib2/bits.pi@/bits.pi
JSONX_PI_FILES := ../lib2/jsonx.pi ../lib2/bits.pi

# cp2 (lib2/cp2.pi, with built-in udf expansion; it delegates to
# lib2/udf.pi) and its source dependencies, for the  x_cp2_udf_native.pi
# example.  As with the udf files these land at the filesystem root: the
# wasm CWD is "/", where  import cp2.  and  include "cp_sat_mip_smt.pi"
# look.  The precompiled in-image  cp  module (imported by cp2) needs no
# source here.
CP2_PRELOADS := \
  --preload-file ../lib2/cp2.pi@/cp2.pi \
  --preload-file ../lib/common_constr.pi@/common_constr.pi \
  --preload-file ../lib/cp_sat_mip_smt.pi@/cp_sat_mip_smt.pi \
  --preload-file ../lib/global_reif.pi@/global_reif.pi \
  --preload-file ../lib/global_reif_graph.pi@/global_reif_graph.pi

# sat2 (lib2/sat2.pi, with built-in udf expansion; it delegates to
# expansion) and its source dependencies, for the  x_sat2_udf_native.pi
# lib2/udf.pi) for the x_sat2_udf_native.pi example.  Lands at the
# filesystem root like the cp2 files.  The precompiled in-image  sat
# module (imported by sat2) needs no source here; common_constr /
# cp_sat_mip_smt are shared with the cp2 block.
SAT2_PRELOADS := \
  --preload-file ../lib2/sat2.pi@/sat2.pi \
  --preload-file ../lib/common_constr.pi@/common_constr.pi \
  --preload-file ../lib/cp_sat_mip_smt.pi@/cp_sat_mip_smt.pi \
  --preload-file ../lib/global_reif.pi@/global_reif.pi \
  --preload-file ../lib/global_reif_graph.pi@/global_reif_graph.pi

# gfx_web (lib2/gfx_web.pi, the webasm graphics backend): a pure-Picat +
# builtins implementation of the 2D drawing API (it imports no module --
# not so/timex/gl3d, not even io -- so open/write_byte/close, to_string,
# reverse, new_map are all builtins) that renders to the browser canvas
# through the /gfx_frame command stream.  It loads in the webasm build
# where lib2/graphics.pi cannot (graphics imports the native-only
# so/timex/gl3d).
#
# It is preloaded under BOTH names:
#   /gfx_web.pi   the backend's own name (tests and internal use)
#   /graphics.pi  so a user program's  import graphics.  works UNCHANGED
#                 in webasm -- the same source runs natively against
#                 lib2/graphics.pi's X11/GLX backend and here against
#                 /gfx_frame.  Because the completion engine offers a
#                 module's exports by scanning that module's own source
#                 for predicate heads, graphics's exports (window, rect,
#                 disc, line, text, color, show, ...) are offered for
#                 tab completion exactly as they are natively.  Like the
#                 jsonx/bits files it lands at the filesystem root,
#                 because the wasm loader finds module sources in the
#                 CWD, not in /lib2.
GFXWEB_PRELOADS := \
  --preload-file ../lib2/gfx_web.pi@/gfx_web.pi \
  --preload-file ../lib2/gfx_web.pi@/graphics.pi

# dom_web (lib2/dom_web.pi, the DOM-as-a-Picat-term UI runtime): pure
# Picat (imports jsonx and util, both preloaded) that renders an el-term
# into /dom_frame and polls /dom_events for the page's forwarded events.
# It is the backend of webasm/browser/ui.html, the page that runs the
# x_dom_* examples: the page is ONE el-term, the event handlers are
# Picat.  Lands at the filesystem root like the jsonx/bits files, because
# the wasm loader finds module sources in the CWD, not in /lib2.
DOMWEB_PRELOADS := \
  --preload-file ../lib2/dom_web.pi@/dom_web.pi
DOMWEB_PI_FILES := ../lib2/dom_web.pi

# util (lib/util.pi) and timex (lib2/timex.pi): the two library modules
# the animation examples import alongside graphics -- balls, chirp,
# cubeballs, graphics_tour, knight_tour, matshow_demo and watch all do.
# Without them an `import util.` or `import timex.` fails at load, so no
# animation could run in the browser no matter how complete the graphics
# backend was.  They land at the filesystem root, for the same reason
# jsonx/bits do: the wasm loader finds module sources in the CWD, not in
# /lib2.
#
# timex is four one-line wrappers over bp.c_now_ms / bp.c_mono_ms /
# bp.c_sleep_us, and those live in generic.c, which is NOT part of the
# wasm build -- so the module loaded but every call died on an
# unregistered predicate.  webasm/browser_stub.c re-registers all three
# on top of emscripten_date_now / emscripten_get_now / emscripten_sleep,
# so timex works unchanged.  util is pure Picat; its handful of bp.*
# references are only reached by the predicates that need them
# (list_matrix_to_array_matrix, permutation, nextto, split), none of
# which the animations call.
UTIL_PRELOADS := \
  --preload-file ../lib/util.pi@/util.pi \
  --preload-file ../lib2/timex.pi@/timex.pi
UTIL_PI_FILES := ../lib/util.pi ../lib2/timex.pi
GFXWEB_PI_FILES := ../lib2/gfx_web.pi

EMFLAGS := -sMODULARIZE=1 -sEXPORT_NAME=PicatWasm \
            -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=16777216 \
            -sINITIAL_MEMORY=67108864 \
            -sMAXIMUM_MEMORY=4294967296 \
            -sNO_EXIT_RUNTIME=1 \
            -sASYNCIFY=1 \
            -sINVOKE_RUN=0 \
            -sEXPORTED_FUNCTIONS='["_browser_boot","_browser_rerun","_browser_lint"]' \
            -sEXPORTED_RUNTIME_METHODS='["FS","ccall"]' \
            --preload-file $(LIB2)@/lib2 \
            --preload-file examples@/examples \
            $(UDF_PRELOADS) \
            $(FP_PRELOADS) \
            $(JSONX_PRELOADS) \
            $(GFXWEB_PRELOADS) \
            $(DOMWEB_PRELOADS) \
            $(UTIL_PRELOADS) \
            $(CP2_PRELOADS) \
            $(SAT2_PRELOADS) \
            $(ASPIC_PRELOADS) \
            $(DATA_PRELOADS) \
            -lc++ -lc++abi

OBJS := $(STAGE_C:$(STAGE)/%.c=$(STAGE)/%.o) $(STAGE_E:$(STAGE)/%.c=$(STAGE)/%.o) \
        $(STAGE_F:$(STAGE)/%.c=$(STAGE)/%.o) $(FANN_CPP_O) $(GLUE_O) $(STAGE_K_O)

# Two passes: make resolves the pattern rules for build/stage/*.o only
# once the staged .c files exist, so the first pass stages the sources
# and the second compiles + links.
all:
	$(MAKE) $(STAGE)/stamp
	$(MAKE) $(DIST)/picat.js

# ---- stage: copy sources, apply patches to the COPY -----------------
# (add .patch files to patches/ -- they are applied to the staged
#  copy in lexicographic order, never to the tree itself; after
#  adding/removing a patch run `make clean` first)
$(STAGE)/stamp: $(CORE_C) $(ESP_C) $(FANN_C) $(FANN_CPP) $(KISSAT_SRC) \
                $(DATA_SRC) \
                browser_stub.c $(wildcard patches/*.patch) $(GIT_STAMP)
# $(GIT_STAMP) is a prerequisite so a commit bump recreates the stage and
# recompiles every object with the CURRENT commit baked in (the gitstamp
# rule only rewrites the file when the value changes, so an unchanged
# commit does not force this rebuild)
	rm -rf $(STAGE)
	mkdir -p $(STAGE)/espresso $(STAGE)/fann/src/include $(STAGE)/kissat/src
	cp $(CORE_C) $(STAGE)/
	# included (not compiled) by toam.c:
	cp $(EMU)/jmp_table.c $(STAGE)/
	# stand-ins for symbols whose sources are excluded (see above):
	cp browser_stub.c $(STAGE)/
	cp $(EMU)/*.h $(STAGE)/
	cp $(ESP_C) $(STAGE)/espresso/
	cp $(wildcard $(EMU)/espresso/*.h) $(STAGE)/espresso/ 2>/dev/null || true
	cp $(FANN_C) $(STAGE)/fann/src/
	cp $(FANN_CPP) $(STAGE)/fann/
	cp $(wildcard $(EMU)/fann/src/include/*.h) $(STAGE)/fann/src/include/
	cp $(KISSAT_SRC) $(STAGE)/kissat/src/
	cp $(wildcard $(EMU)/kissat/src/*.h) $(STAGE)/kissat/src/ \
	    2>/dev/null || true
	@for p in $(wildcard patches/*.patch); do \
	  echo "applying $$p to staged copy"; \
	  patch -p1 -d $(STAGE) --batch < $$p || exit 1; \
	done
	touch $@

# ---- compile (parallel-friendly) -------------------------------------
$(STAGE)/%.o: $(STAGE)/%.c
	$(EMCC) $(CFLAGS) -c $< -o $@

$(STAGE)/espresso/%.o: $(STAGE)/espresso/%.c
	$(EMCC) $(CFLAGS) -c $< -o $@

$(FANN_CPP_O): $(STAGE)/fann/fann_interface.cpp
	$(EMCXX) $(CFLAGS) -c $< -o $@

$(STAGE)/kissat/kis_%.o: $(STAGE)/kissat/src/%.c
	$(EMCC) $(KISSAT_FLAGS) -c $< -o $@

# ---- link -------------------------------------------------------------
$(DIST)/picat.js: $(STAGE)/stamp $(OBJS) browser/index.html \
                  browser/completion.js browser/ui.html browser/host.html \
                  lib/picat-dom.js \
                  $(wildcard examples/*) $(DATA_SRC) $(ASPICTOOLS) \
                  $(LIB_PRELOAD_FILES) $(JSONX_PI_FILES) $(GFXWEB_PI_FILES) \
                  $(DOMWEB_PI_FILES) \
                  $(UTIL_PI_FILES) $(GIT_STAMP)
	mkdir -p $(DIST)
	$(EMCC) $(CFLAGS) $(OBJS) $(EMFLAGS) -o $@
	sed 's/__PICAT_BUILD_ID__/$(BUILD_ID)/g' browser/index.html > $(DIST)/index.html
	sed 's/__PICAT_BUILD_ID__/$(BUILD_ID)/g' browser/ui.html > $(DIST)/ui.html
	sed 's/__PICAT_BUILD_ID__/$(BUILD_ID)/g' browser/host.html > $(DIST)/host.html
	cp browser/completion.js $(DIST)/completion.js
	cp lib/picat-dom.js $(DIST)/picat-dom.js

serve: $(DIST)/picat.js
	@echo "serving $(DIST) on http://localhost:8000 (Ctrl-C to stop)"
	cd $(DIST) && python3 -m http.server 8000

clean:
	rm -rf $(BUILDDIR) $(DIST)

.PHONY: all serve clean
