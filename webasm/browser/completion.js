/* completion.js -- the Picat tab-completion engine, shared by the
   webasm page (browser/index.html) and the VS Code extension
   (vscode-picat/).  One source of truth: the pools, the contexts and
   the candidate logic live here; the hosts keep only thin wrappers.
   UMD: window.PicatCompletion in the browser, module.exports in
   Node. */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.PicatCompletion = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  /* the common Picat names: built-ins, keywords, directives (buffer
     words usually carry the file-specific ones).  The keywords are
     the emu's own completion list (emu/getline.c gl_keywords):
     import include module end_module table tablemode index external
     foreach foreach_from while do end once if then elseif else catch
      finally throw try -- plus main (the conventional entry
      predicate). */
  /* Only names that are in scope WITHOUT an import: the Picat docs
     say basic, math, io and sys are imported by default, so the pool
     holds the names defined in those modules (verified against their
     lib sources) plus the language keywords.  The other libraries'
     names (cp/sat/util/...) enter the pool only through the explicit
     "import X." scan below -- a buffer that does not import them
     must not see them. */
  var WORD_POOL = [
    'abort','abs','append','atom','between','catch','ceiling','close','cond',
    'copy_term','cos','delete','delete_all','do','else','elseif','end',
    'end_module','exp','external','findall','floor','foreach','get','ground',
    'halt','has_key','if','import','in','include','integer','keys','last',
    'length','list','log','main','map','max','member','min','mod','module',
    'new_array','new_map','nl','nonvar','nth','number','once','open',
    'parse_term','print','printf','println','put','random','read_file_bytes',
    'read_file_lines','read_int','read_line','read_real','real','rem',
    'reverse','round','select','sort','sort_down','sqrt','string','sum',
    'table','tablemode','tan','then','throw','time','time2','to_lowercase',
    'to_uppercase','values','var','while','write','writef','zip'
  ];

  /* the exports of the standard compiled-in libs (curated from their
     lib/ sources) and of the lib2 modules the release ships (curated
     from their sources, so the completion works without the module
     file at hand); everything else comes from the module's own source */
  var MODULE_EXPORTS = {
    graphics: ['autofit','camera','camera_top','clear','color','disc',
               'draw','dump','examination','examine2d','fps_report',
               'item','line','matrix','mesh','plot','plot3d','plot_push',
               'plot_update','poll','quit','rect','setz','show',
                'take_events','text','wait','wait_click','wait_key','width','window',
               'winclose','winexists','winsize'],
    cp: ['acyclic','acyclic_d','all_different','all_different_except_0',
         'all_different_except_0_aux','all_distinct','alldifferent_except_0',
         'assignment','check_args_lex','check_matrix','check_neqs_args',
         'circuit','cumulative','diffn','disjunctive_tasks','eahc_sat',
         'element','element0','fd_degree','fd_min_max','fd_set_false',
         'findall','foreach','global_cardinality','handle_exception','hcp',
         'indomain','indomain_down','lex_le','lex_le_aux','lex_lt',
         'lex_lt_aux','matrix_element','matrix_element0','neqs','notin',
         'nvalue','path','path_d','regular','regular_constr','reset_store',
         'scc','scc_d','serialized','solve','solve_all','solve_once',
         'solve_suspended','subcircuit','table_in','table_notin','throw',
         'tree','watch_lex_le','watch_lex_lt'],
    sat: ['acyclic','acyclic_d','all_different','all_different_except_0',
          'all_distinct','alldifferent_except_0','argument','eahc_sat',
          'element','element0','findall','handle_exception','hcp','path',
          'path_d','reset_store','scc','scc_d','solve','solve_all',
          'solve_once','solve_once_aux','tree'],
    util: ['array_matrix_to_list','array_matrix_to_list_matrix',
           'chunks_of','columns','diagonal1','diagonal2','drop','drop_aux',
           'find','find_first_of','find_ignore_case','find_last_of',
           'find_list_first_of','find_list_last_of',
           'find_struct_first_of','find_struct_last_of','foreach','join',
           'join_aux','list_matrix_to_array_matrix','lstrip','matrix_multi',
           'nextto','once','permutation','permutations','power_set',
           'replace','replace_at','replace_aux','replace_list_at','rows',
           'rstrip','split','strip','take','take_aux','transpose'],
    io: ['at_end_of_stream','close','flush','nl','open','peek_byte',
         'peek_char','print','printf','println','read_atom','read_byte',
         'read_char','read_char_code','read_file_bytes','read_file_chars',
         'read_file_codes','read_file_lines','read_file_terms',
         'read_file_tokens','read_int','read_line','read_number',
         'read_picat_token','read_real','read_term','readln','write',
         'write_byte','write_char','write_char_code','writef','writeln'],
    /* bp: the FFI bridge's Picat-level cpreds -- they live at the C
       level (emu/parvm.c, the fann bridge, the satext bridge) and have
       NO .pi source, so a source scan can never find them; the names
       are the ones the pvm/fann/satext examples actually call
       (exs/parallel/pvm, exs/nn/xor, lib2/satext.pi).  The `bp.` left
       side is not an importable module, so this list joins the method
       pool for it. */
    bp: ['c_satext_last_status','c_satext_set_solver','c_satext_solve',
         'c_wall_ms','picat_get_data_in_out','picat_getenv',
         'pi_fann_create_standard','pi_fann_destroy',
         'pi_fann_destroy_train','pi_fann_init_weights',
         'pi_fann_length_train_data','pi_fann_read_train_from_file',
         'pi_fann_run','pi_fann_save','pi_fann_save_train',
         'pi_fann_set_activation_function_hidden',
         'pi_fann_set_activation_function_output',
         'pi_fann_set_activation_steepness_hidden',
         'pi_fann_set_activation_steepness_output',
         'pi_fann_set_bit_fail_limit','pi_fann_set_train_stop_function',
         'pi_fann_set_training_algorithm','pi_fann_train_on_data',
         'pi_get_data_in_out','pvm_claim','pvm_chunk','pvm_collect',
         'pvm_delegate','pvm_fork','pvm_fork_lb','pvm_fork_rw',
         'pvm_report','pvm_solution','pvm_worker_id']
  };

  /* the dot-callable predicates and functions: in Picat the dot is the
     functional call -- "abc".len, A.map(to_int) -- so a dot whose left
     side is not an imported module is an object, and the completion on
     its right comes from this pool of first-argument calls (grounded in
     the basic/util/io/fp head lists) */
  var METHOD_POOL = ['abs','append','apply','arity',
    'array_matrix_to_list_matrix','atom','atom_chars',
    'atom_codes','avg','bind','call','callv','ceil','chr','comp','compose',
    'copy_term','count_all','delete','delete_all','drop','elements',
    'factorial','find','find_all','find_first_of','findall','first',
    'flatten','float','floor','fold','flush','get','has_key',
    'hash_code','head','heap_is_empty','heap_pop','heap_push','heap_size',
    'heap_to_list','heap_top','insert','insert_ordered','int','integer',
    'is_palindromic','join','keys','last','len','length','lowercase',
    'map','map_to_list','max','member','membchk','min','mod','name','nextto',
    'nl','nth','number_chars','number_codes','once','permutation',
    'post_event','post_event_any','post_event_bound','post_event_dom',
    'post_event_ins','print','printf','println','prod','put','read_line',
    'readln','real',
    'reduce','rem','remove_dups','replace','reverse','round','second',
    'second_of_pair','select','size','slice','sort','sort_down',
    'sort_down_remove_dups',
    'sort_remove_dups','split','sqrt','strip','subsumes','sum','tail',
    'take','to_array','to_atom','to_binary_string','to_codes','to_float','to_fstring',
    'to_hex_string','to_int','to_integer','to_list','to_lowercase',
    'to_number','to_oct_string','to_real','to_string','to_uppercase',
    'transpose','uppercase','values','write','writef',
    'writeln','zip'];

    /* the importable modules: the compiled-in standard libs, the
       modules the buffer declares, and the .pi files the host's
       filesystem offers (text is the buffer, fsModuleNames the raw
       file names to filter).  Only what is actually importable is
       proposed: the webasm build compiles in cp/sat/util/io but ships
       no graphics, so graphics is offered only when the host offers
       graphics.pi (the native release and the VS Code extension do).
       The wasm loader finds module sources in the CWD, not in /lib2.
       Exception: aspic_runtime_template is the stage-1 template, not
       an importable module -- the two-phase ASP execution generates
       /aspic_runtime.pi from it at run time, so the completion offers
       aspic_runtime even before the first run. */
  function importableModules(text, fsModuleNames) {
    var mods = { cp: 1, sat: 1, util: 1, io: 1,
                 aspic_runtime: 1 }, m;
    var re = /^\s*module\s+([A-Za-z_]\w*)\s*\./gm;
    while ((m = re.exec(text))) mods[m[1]] = 1;
    if (fsModuleNames) fsModuleNames.forEach(function (f) {
      var mm = f.match(/^([A-Za-z_]\w*)\.pi$/);
      if (mm && mm[1] !== 'aspic_runtime_template') mods[mm[1]] = 1;
    });
    return Object.keys(mods);
  }

  /* the exports of one module: the curated map for the standard libs,
     else the heads scanned from the module's own .pi source
     (readSource(mod) returns the source string or null) */
  function moduleExports(mod, readSource) {
    if (MODULE_EXPORTS[mod]) return MODULE_EXPORTS[mod];
    var src = readSource ? readSource('/' + mod + '.pi') : null;
    if (!src) return [];
    var heads = {}, re = /^\s*([a-z][A-Za-z0-9_]*)\s*[\(=]/gm, m;
    while ((m = re.exec(src))) heads[m[1]] = 1;
    return Object.keys(heads);
  }

  /* what the caret is completing: an import's module name, a
     module-qualified predicate (cp.s -> only cp's exports), an object's
     predicate or function ("abc".l -> the dot-callable pool; the dot in
     Picat is the functional call, so a dot whose left side is not an
     imported module is an object, and a chain like
     "abc".split(",").le completes its last segment from the pool), or a
     plain word.  mods = the importableModules() result. */
  function completionContext(text, start, mods) {
    var before = text.slice(Math.max(0, start - 200), start);
    var m = before.match(/([A-Za-z_]\w*)\.$/);
    if (m) {
      if (mods && mods.indexOf(m[1]) >= 0)
        return { kind: 'qualified', mod: m[1] };
      /* the left atom rides along: a known non-importable module (bp,
         the FFI bridge) has curated exports in MODULE_EXPORTS that join
         the method pool for it */
      return { kind: 'method', mod: m[1] };
    }
    /* a dot whose left side is not a bare atom: a computed object
       ("abc".split(",").le, A[1].fi) is still a method call */
    if (/[)"'\]]\.$/.test(before)) return { kind: 'method' };
    if (/\bimport\s+$/.test(before)) return { kind: 'import' };
    return { kind: 'plain' };
  }

  /* the candidates for one context: opts.mode ('src' or 'input' --
     the input file view completes from the buffer words only),
     opts.moduleNames (the importableModules() result),
     opts.readSource(mod) for the module source scan */
  function candidatesFor(text, prefix, ctx, opts) {
    opts = opts || {};
    var words = {}, re = /[A-Za-z_][A-Za-z0-9_]*/g, m, out = [], w;
    if (ctx.kind === 'import') {
      if (opts.moduleNames) {
        opts.moduleNames.forEach(function (x) { words[x] = 1; });
      }
    } else if (ctx.kind === 'qualified') {
      moduleExports(ctx.mod, opts.readSource).forEach(function (x) {
        words[x] = 1;
      });
    } else if (ctx.kind === 'method') {
      /* the left atom's curated exports (bp, the FFI bridge: its cpreds
         have no .pi source) join the dot-callable pool */
      if (ctx.mod && MODULE_EXPORTS[ctx.mod]) {
        MODULE_EXPORTS[ctx.mod].forEach(function (x) { words[x] = 1; });
      }
      METHOD_POOL.forEach(function (x) { words[x] = 1; });
    } else {
      while ((m = re.exec(text)) !== null) words[m[0]] = 1;
      if (opts.mode !== 'input') {
        WORD_POOL.forEach(function (x) { words[x] = 1; });
        /* the exports of the modules the buffer imports -- only the
           ones actually importable on this host: a buffer may say
           "import graphics." where graphics.pi does not exist (the
           webasm build ships no graphics), and offering its exports
           would be a lie */
        var ire = /^\s*import\s+([A-Za-z_]\w*)\s*\./gm, im;
        while ((im = ire.exec(text))) {
          if (opts.moduleNames && opts.moduleNames.indexOf(im[1]) < 0)
            continue;
          moduleExports(im[1], opts.readSource).forEach(function (x) {
            words[x] = 1;
          });
        }
      }
    }
    for (w in words)
      if (w !== prefix && w.indexOf(prefix) === 0) out.push(w);
    out.sort();
    return out;
  }

  /* the word under a caret position: the identifier around pos -- the
     prefix is the part BEFORE the caret, end the word's last character
     + 1 (the caret may sit mid-word, so the word can extend past it) */
  function wordAtCaret(text, pos) {
    var i = pos;
    while (i > 0 && /[A-Za-z0-9_]/.test(text.charAt(i - 1))) i--;
    var j = pos;
    while (j < text.length && /[A-Za-z0-9_]/.test(text.charAt(j))) j++;
    return { start: i, end: j, prefix: text.slice(i, pos) };
  }

  return {
    WORD_POOL: WORD_POOL,
    METHOD_POOL: METHOD_POOL,
    MODULE_EXPORTS: MODULE_EXPORTS,
    importableModules: importableModules,
    moduleExports: moduleExports,
    completionContext: completionContext,
    candidatesFor: candidatesFor,
    wordAtCaret: wordAtCaret
  };
});
