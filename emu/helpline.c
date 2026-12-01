/* Online help for the picat REPL.
 *
 * A line that ends with '?' (submitted with enter) is intercepted inside
 * the line editor (getline.c): the help for the LAST word of the line is
 * printed below, and the line itself stays in the editor so editing can
 * proceed -- exactly like the TAB completion listing.  The line is never
 * handed to the picat compiler and not added to the history.  Without
 * the line editor (use_gl_getline = 0) the caller (c_GET_NONEMPTY_LINE
 * in getline.c) swallows the line and re-reads instead.
 *
 * The picat path's sources are searched for what they say about NAME:
 *   - a file NAME.pi in the current folder or the path folders: its
 *     leading comment block (the module doc);
 *   - otherwise: the clauses that define NAME in the .pi sources on
 *     the path, each with the comment block right above it.
 * When nothing is found: what the running system knows about NAME
 * (the arities from the symbol table).
 *
 * The path walk mirrors the completion in getline.c: the VM rewrites
 * PICATPATH to its first component at startup (see init.c) and keeps
 * the full list in PICATPATH_LIST.
 */

#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <dirent.h>
#include "basic.h"
#include "getline.h"
#include "term.h"

#define HELP_MAX_MATCHES 3

static int
help_word_char(int c)
{
    return isalnum(c) || c == '_' || c == '\'' || c == '#' || c == '$';
}

/* if line ends with '?' (modulo trailing whitespace), extract the last
   word before it into name and return 1 (a bare '?' gives an empty
   name); return 0 otherwise */
static int
help_query(char *line, char *name, int size)
{
    size_t len, wend;
    int n = 0;

    if (line == 0) return 0;
    len = strlen(line);
    while (len > 0 && (line[len-1] == ' ' || line[len-1] == '\t' ||
                       line[len-1] == '\r' || line[len-1] == '\n'))
        len--;
    if (len == 0 || line[len-1] != '?') return 0;
    wend = len - 1;                    /* the '?' */
    while (wend > 0 && (help_word_char((unsigned char)line[wend-1]) ||
                        line[wend-1] == '.' || line[wend-1] == ':'))
        wend--;
    while (wend < len - 1 && n < size - 1)
        name[n++] = line[wend++];
    name[n] = '\0';
    return 1;
}

/* print the leading comment block of a file (the module doc): the
   initial %-lines, or a leading block comment */
static void
print_header(FILE *f)
{
    char line[4096];

    rewind(f);
    while (fgets(line, sizeof(line), f)) {
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (s[0] == '%') {
            fputs(line, stdout);
        } else if (strncmp(s, "/*", 2) == 0) {
            fputs(line, stdout);
            if (strstr(line, "*/") == NULL) {
                while (fgets(line, sizeof(line), f)) {
                    fputs(line, stdout);
                    if (strstr(line, "*/") != NULL) break;
                }
            }
            return;
        } else {
            return;
        }
    }
}

/* does stripped line s start a clause for name? */
static int
head_match(char *s, char *name)
{
    size_t n = strlen(name);

    if (strncmp(s, name, n) != 0) return 0;
    if (s[n] == '(' || s[n] == ')' || s[n] == '\0') return 1;
    if (s[n] == ' ' || s[n] == '\t') return 1;
    return 0;
}

/* the name of the clause head starting at stripped line s; 0 if the
   line does not start one */
static int
head_name(char *s, char *name, int size)
{
    int n = 0;

    if (!help_word_char((unsigned char)s[0])) return 0;
    while (help_word_char((unsigned char)s[n]) && n < size - 1) {
        name[n] = s[n];
        n++;
    }
    name[n] = '\0';
    if (n == 0) return 0;
    if (s[n] == '(' || s[n] == ')' || s[n] == ' ' || s[n] == '\t' ||
        s[n] == '.') return 1;
    return 0;
}

/* walk the file; print the clauses that define name, each preceded by
   the comment block right above it */
static void
scan_file(const char *path, char *name, int *count)
{
    FILE *f;
    char line[4096], comm[8192];
    int pending = 0;               /* the previous lines were a comment block */
    int in_body = 0;               /* the clause body is being printed */
    int body_lines = 0;
    size_t len;

    f = fopen(path, "r");
    if (f == 0) return;
    comm[0] = '\0';
    while (fgets(line, sizeof(line), f)) {
        int col0 = (line[0] != ' ' && line[0] != '\t');
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (in_body) {
            fputs(line, stdout);
            body_lines++;
            len = strlen(s);
            while (len > 0 && (s[len-1] == '\n' || s[len-1] == ' ' ||
                               s[len-1] == '\t' || s[len-1] == '\r'))
                len--;
            if (len > 0 && s[len-1] == '.')
                in_body = 0;
            else if (body_lines >= 6) {
                printf("    ...\n");
                in_body = 0;
            }
            continue;
        }
        if (s[0] == '%' || strncmp(s, "/*", 2) == 0) {
            if (!pending)
                comm[0] = '\0';    /* a new run of comments */
            strncat(comm, line, sizeof(comm) - strlen(comm) - 1);
            pending = 1;
            continue;
        }
        if (strncmp(s, "*/", 2) == 0) continue;
        len = strlen(s);
        if (len <= 1) {            /* a blank line ends the run of comments */
            pending = 0;
            comm[0] = '\0';
            continue;
        }
        if (col0 && head_match(s, name)) {
            fputs(comm, stdout);   /* the comment block right above */
            fputs(line, stdout);
            in_body = 1;
            body_lines = 0;
            pending = 0;
            comm[0] = '\0';
            (*count)++;
            if (*count >= HELP_MAX_MATCHES) break;
        } else {
            pending = 0;
            comm[0] = '\0';
        }
    }
    fclose(f);
}

static void
list_matches(const char *dir, char *name, int *count)
{
    DIR *d;
    struct dirent *e;
    char path[8192];
    size_t len;

    d = opendir(dir);
    if (d == 0) return;
    while ((e = readdir(d)) != 0) {
        len = strlen(e->d_name);
        if (len < 4 || len > 200) continue;
        if (strcmp(e->d_name + len - 3, ".pi") != 0) continue;
        snprintf(path, sizeof(path), "%s/%s", dir, e->d_name);
        scan_file(path, name, count);
        if (*count >= HELP_MAX_MATCHES) break;
    }
    closedir(d);
}

static void
walk_paths(char *name, int *count)
{
    char dirbuf[4096];
    char *path_env, *p, *q;
    int len;

    list_matches(".", name, count);
    if (*count >= HELP_MAX_MATCHES) return;
    path_env = getenv("PICATPATH_LIST");
    if (!path_env) path_env = getenv("PICATPATH");
    if (!path_env) return;
    p = path_env;
    while (*p && *count < HELP_MAX_MATCHES) {
        q = strchr(p, ':');
        if (!q) q = p + strlen(p);
        len = (int)(q - p);
        if (len > 0 && len < (int)sizeof(dirbuf) - 2) {
            strncpy(dirbuf, p, len);
            dirbuf[len] = '\0';
            list_matches(dirbuf, name, count);
        }
        p = (*q) ? q + 1 : q;
    }
}

/* list the arities the running system knows for name */
static void
report_symtab(char *name)
{
    int b, found = 0;
    SYM_REC_PTR p;
    size_t n = strlen(name);

    printf("  the running system knows:");
    for (b = 0; b < BUCKET_CHAIN; b++) {
        p = sym_hash_table[b];
        while (p) {
            if (GET_LENGTH(p) == n && strncmp(GET_NAME(p), name, n) == 0) {
                printf(" %s/%d%s", name, (int)GET_ARITY(p),
                       GET_ETYPE(p) == C_PRED ? " (builtin)" : "");
                found = 1;
            }
            p = GET_NEXT(p);
        }
    }
    if (!found)
        printf(" nothing (not loaded)");
    printf("\n");
}

/* does key (NAME.pi) exist in dir? fill path and return 1 (dir == 0 or
   empty: the current folder, i.e. just key) */
static int
module_path_in(const char *dir, const char *key, char *path, int size)
{
    FILE *t;

    if (dir == 0 || *dir == '\0')
        snprintf(path, size, "%s", key);
    else
        snprintf(path, size, "%s/%s", dir, key);
    t = fopen(path, "r");
    if (t == 0) return 0;
    fclose(t);
    return 1;
}

/* search key (NAME.pi) in the current folder and the path folders; fill
   path and return 1 if found */
static int
module_path_find(const char *key, char *path, int size)
{
    char dirbuf[4096];
    char *path_env, *p, *q;
    int len;

    if (module_path_in(0, key, path, size)) return 1;
    path_env = getenv("PICATPATH_LIST");
    if (!path_env) path_env = getenv("PICATPATH");
    if (!path_env) return 0;
    p = path_env;
    while (*p) {
        q = strchr(p, ':');
        if (!q) q = p + strlen(p);
        len = (int)(q - p);
        if (len > 0 && len < (int)sizeof(dirbuf) - 2) {
            strncpy(dirbuf, p, len);
            dirbuf[len] = '\0';
            if (module_path_in(dirbuf, key, path, size)) return 1;
        }
        p = (*q) ? q + 1 : q;
    }
    return 0;
}

/* look for key (NAME.pi) in dir (dir == 0: the current folder); if
   found, print its leading comment block; return 1 if found */
static int
module_header_in(const char *dir, const char *key)
{
    char path[8192];
    FILE *t;

    if (!module_path_in(dir, key, path, sizeof(path))) return 0;
    printf("  from %s:\n", path);
    t = fopen(path, "r");
    if (t == 0) return 0;
    print_header(t);
    fclose(t);
    return 1;
}

/* the names of the predicates/functions defined in module (its
   <module>.pi source, searched in the current folder and the path
   folders) that start with prefix (plen chars, 0 = all); calls
   add(name, ctx) for each; returns the number of names found */
int
helpline_module_names(const char *module, const char *prefix, int plen,
                      void (*add)(const char *name, void *ctx), void *ctx)
{
    static char *directives[] = {
        "module", "import", "include", "end_module", "table", "tablemode",
        "index", "external", 0 };
    char key[1024], path[8192], nm[512], line[4096];
    FILE *f;
    char **d;
    int n = 0;

    snprintf(key, sizeof(key), "%s.pi", module);
    if (!module_path_find(key, path, sizeof(path))) return 0;
    f = fopen(path, "r");
    if (f == 0) return 0;
    while (fgets(line, sizeof(line), f)) {
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (*s == '%') continue;               /* a comment line */
        if (line[0] == ' ' || line[0] == '\t') continue;   /* not a head */
        if (!head_name(s, nm, sizeof(nm))) continue;
        for (d = directives; *d != 0; d++)     /* a file directive, not a
                                                  predicate definition */
            if (strcmp(nm, *d) == 0) break;
        if (*d != 0) continue;
        if (plen == 0 || (strlen(nm) >= (size_t)plen &&
                          strncmp(nm, prefix, plen) == 0)) {
            add(nm, ctx);
            n++;
        }
    }
    fclose(f);
    return n;
}

/* if line ends with '?' (submitted with enter), print what the sources
   say about its last word below the line and return 1 (the line stays
   in the editor / is re-read, it is not compiled); return 0 otherwise */
int
show_help_if_query(char *line)
{
    char name[512], key[1024];
    int found_head = 0, count = 0;

    if (!help_query(line, name, sizeof(name))) return 0;

    printf("\n");                      /* the help goes below the line */
    if (name[0] == '\0') {
        printf("(no name before ? -- usage: name?, e.g. plot?)\n\n");
        fflush(stdout);
        return 1;
    }

    /* a qualified name (module.name or module::name)? help from the
       module's own source */
    {
        char *sep = name;
        while (*sep != '\0' && *sep != '.' && *sep != ':') sep++;
        if (sep != name && *sep != '\0') {
            size_t mlen = (size_t)(sep - name);
            char mod[512];
            char *bare = sep;
            while (*bare == '.' || *bare == ':') bare++;
            memcpy(mod, name, mlen);
            mod[mlen] = '\0';
            if (*bare == '\0') {
                /* "mod.?" -- the module doc */
                memmove(name, mod, mlen + 1);
            } else {
                char path[8192], key2[1024];
                int cnt = 0;
                printf("=== %s ===\n", name);
                snprintf(key2, sizeof(key2), "%s.pi", mod);
                if (module_path_find(key2, path, sizeof(path))) {
                    printf("  from %s:\n", path);
                    scan_file(path, bare, &cnt);
                    if (cnt == 0)
                        report_symtab(bare);
                } else
                    report_symtab(bare);
                printf("\n");
                fflush(stdout);
                return 1;
            }
        }
    }

    printf("=== %s ===\n", name);

    /* 1. the module file NAME.pi */
    snprintf(key, sizeof(key), "%s.pi", name);
    found_head = module_header_in(0, key);
    if (!found_head) {
        char path[8192];
        FILE *t;
        if (module_path_find(key, path, sizeof(path))) {
            printf("  from %s:\n", path);
            found_head = 1;
            t = fopen(path, "r");
            if (t != 0) {
                print_header(t);
                fclose(t);
            }
        }
    }

    /* 2. the clauses in the .pi sources */
    if (!found_head)
        walk_paths(name, &count);

    /* 3. nothing in the sources: what the running system knows */
    if (!found_head && count == 0)
        report_symtab(name);

    printf("\n");
    fflush(stdout);
    return 1;
}
