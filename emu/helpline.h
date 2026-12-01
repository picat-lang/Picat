/* the names of the predicates/functions defined in module (its
   <module>.pi source, searched in the current folder and the path
   folders) that start with prefix (plen chars, 0 = all); calls
   add(name, ctx) for each; returns the number of names found */
int helpline_module_names(const char *module, const char *prefix, int plen,
                          void (*add)(const char *name, void *ctx),
                          void *ctx);
