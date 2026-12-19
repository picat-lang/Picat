# exs/webserver/cmusic -- the vendored constrained-music composition core

This directory is a VENDORED COPY of the Picat composition core of the
upstream project **constrained-music**:

* upstream: https://github.com/avrilfanomar/constrained-music
  ("A constraint-based music generation system written in Picat.  Uses
  constraint programming to synthesize melodic music that respects
  musical theory rules while maintaining emotional expressiveness.")
* vendored from the upstream `main` branch, `picat/` directory,
  on 2026-12-19 (upstream commit history 120 commits at that date).
* copied UNCHANGED (47 non-test `.pi` modules, ~21.8k lines; the
  upstream's `test_*.pi` suites were left behind).  All 68 upstream
  `.pi` files compile clean under this repo's Picat (`picat -c`,
  0 failures).
* license: the upstream's **PolyForm Noncommercial License 1.0.0**
  (copyright (c) 2026 Andrii Andriichuk) -- see [LICENSE](LICENSE) in
  this directory, which ships with the modules.  The license permits
  noncommercial use, modification and redistribution; the NOTICE clause
  is satisfied by this LICENSE travelling with the modules.  Commercial
  use of anything embedding this code needs the upstream's separate
  paid license.

## What the modules do

The composition pipeline, in the order `companion.pi` runs it:

* `mood.pi`, `mood_mapping.pi`, `transition.pi` -- the Valence-Arousal
  mood model: a mood is a (valence, arousal) pair in [-1, 1]; a
  transition between two moods is planned as segments with easing.
* `melody.pi`, `music_constraints.pi`, `advanced.pi`, `harmonic.pi`,
  `rhythmic.pi`, `emotional_constraints.pi`, `soft_constraints.pi` --
  each segment's melody is a CP solve under hard constraints (range,
  no augmented seconds, ...) and weighted soft constraints (leap
  recovery, mostly stepwise, ...), minimized instead of failed.
* `genre_profiles.pi`, `constraint_registry.pi`,
  `constraint_selector.pi` -- 15 genre profiles (classical_period,
  baroque, romantic, ...) selecting the constraint sets and parameter
  overrides.
* `humanize.pi`, `accompaniment.pi`, `harmonizer.pi`, `refiner.pi`,
  `motif.pi`, `chord_generator.pi`, `ornaments.pi` -- expression
  curves, velocity jitter, ensemble timing, the left-hand
  accompaniment.
* `midi_export.pi` -- the session JSON writer (metadata /
  tempo_changes / pedal_events / notes), the only output format; the
  upstream's MIDI/audio converters are Python and are NOT vendored.
* `pieces_*.pi`, `music_types.pi`, `temporal.pi`, `scale_utils.pi`,
  `intervals.pi`, `rng.pi`, `validation.pi`, ... -- reference pieces
  and the primitives the pipeline needs.

## How it is used here

`exs/webserver/music_studio.pi` (one level up) imports `companion` and
runs the pipeline IN-PROCESS behind its `POST /api/generate` route --
the whole application is one Picat program, replacing the upstream's
Python FastAPI server (which shelled out to the picat CLI).  The
modules join the module path through PICATPATH:

```bash
cd exs/webserver
PICATPATH=../../lib2:../../lib:cmusic ../../emu/picat music_studio.pi
```

Picat caches each imported module's compiled `.qi` next to the main
script and in this directory; a stale cache shadows an edited source
with no freshness check, so clear `*.qi` here (and in `exs/webserver/`)
when in doubt.

Upstream changes are NOT tracked automatically: to update the vendored
copy, re-copy the upstream `picat/` directory over this one (keeping
this README and the LICENSE) and re-run the checks.
