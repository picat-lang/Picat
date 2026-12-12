# Copies the shared completion engine and the webassembly dist into
# vendor/ (gitignored): after this the extension folder is
# self-contained and packagable into a VSIX.  The webassembly dist
# must be built first (run `make` in ../webasm/, which needs emsdk).
ENGINE  = ../webasm/browser/completion.js
DISTDIR = ../webasm/dist

all: vendor/completion.js vendor/picat.js

vendor/completion.js: $(ENGINE)
	mkdir -p vendor
	cp $(ENGINE) vendor/

vendor/picat.js: $(DISTDIR)/picat.js
	mkdir -p vendor
	cp $(DISTDIR)/picat.js $(DISTDIR)/picat.wasm $(DISTDIR)/picat.data vendor/

test: all
	node test/completion_test.js
	node test/jump_test.js
	node test/runner_test.js
	node test/watches_test.js
	node test/launch_test.js
	node test/output_test.js

# the end-to-end test in a real VS Code: needs a display or xvfb, and
# the VS Code binary at /usr/share/code/code (or edit the path in
# test/run_extension_test.js)
test-ui: all
	xvfb-run -a node test/run_extension_test.js

package: all
	npx --yes @vscode/vsce package --no-dependencies

.PHONY: all test test-ui package
