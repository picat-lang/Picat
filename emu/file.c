/********************************************************************
 *   File   : file.c
 *   Author : Neng-Fa ZHOU Copyright (C) 1994-2026

 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. 
 ********************************************************************/
#include  <string.h>
#include  <stdlib.h>
#include  <stdio.h>
#include <limits.h>
#include "basic.h"
#include "term.h"
#include "bapi.h"
#include "dynamic.h"
#include <sys/types.h>
#include <sys/stat.h>
#include "extern_decl.h"
extern char *string_in;

#ifndef WIN32
#include <dirent.h>
#include <pwd.h>
#include <fcntl.h>
#endif

#ifdef WIN32
#include <time.h>
#include <windows.h>
#include <io.h>
#else
#include <unistd.h>
#include <time.h>
#ifdef DARWIN
#include <sys/time.h>
#else
#include <sys/times.h>
#endif
#include <sys/resource.h>
#endif

#ifdef __MINGW32__
#include <direct.h>
#define mkdir _mkdir
#define rmdir _rmdir
#define S_ISLNK(x) 0
#define S_ISSOCK(x) 0
#endif 

#if defined(WIN32) && !defined(__MINGW32__) 
#define S_ISREG(mode) (mode & S_IFREG)
#define S_ISDIR(mode) (mode & S_IFDIR)
#define S_ISFIFO(mode) (mode & _S_IFIFO)
#define S_ISLNK(mode) 0
#define S_ISSOCK(mode) 0
#endif

#ifdef WIN32
#define CHANGE_FILE_SEPARATOR(buf) replace_str_char(buf, '/', '\\')
#else
#define CHANGE_FILE_SEPARATOR(buf) replace_str_char(buf, '\\', '/')
#endif

#if defined(WIN32) && defined(M64BITS)
#define sys_access(a, b) _access(a, b)
#else
int access(const char *pathname, int mode);
#define sys_access(a, b) access(a, b)
#endif

#define CAR 1
#define CDR 0
#define MAXFILES 40

#define EMIT4(op) {                                                     \
        b4 = (BYTE)(op & 0xff);                                         \
        op >>= 8;                                                       \
        b3 = (BYTE)(op & 0xff);                                         \
        op >>= 8;                                                       \
        b2 = (BYTE)(op & 0xff);                                         \
        op >>= 8;                                                       \
        b1 = (BYTE)op;                                                  \
        putc(b1, curr_out); putc(b2, curr_out); putc(b3, curr_out); putc(b4, curr_out);}

BPLONG line_position = 0;
BPLONG out_line_no = 0;
// static UW16 fileerrors = 0;  /* abort, or not on file errors */
static SYM_REC_PTR user_sym_ptr, user_input_sym_ptr, user_output_sym_ptr, user_error_sym_ptr, sym_ptr;

static FILE *tempfile;
static CHAR full_file_name[MAX_FILE_NAME_LEN];

static char bp_buf[MAX_STR_LEN];

static BPLONG user_word, user_input_word, user_output_word, user_error_word;

int format_output_dest = 0;
extern char chars_pool[MAX_CHARS_IN_POOL];
extern int chars_pool_index;

#define CHECK_CHARS_POOL_OVERFLOW(len)                  \
    if (chars_pool_index+len >= MAX_CHARS_IN_POOL) {    \
        bp_exception = out_of_range;                    \
        return BP_ERROR;                                \
    }

#define CHECK_FILE_INDEX(index)                                         \
    if (index < 0 || index > file_tab_end || file_table[index].fdes == NULL) { \
        bp_exception = could_not_open_stream;                           \
        return BP_ERROR;                                                \
    }


struct ftab_ent
{
    BPLONG mode;  /* 0:read, 1:write, 2:append */
    BPLONG name_atom;  /* name of the stream */
    FILE *fdes;  /* file descriptor for this constant */
    BPLONG aliases;
    BPLONG lastc;
    BPLONG line_no;
    BPLONG line_position;
    BYTE eos;  /* at, past, not */
    BYTE eof_action;  /* ERROR, CODE, or RESET */
    BYTE type;  /* BINARY or TEXT */
    CHAR *qi_tmp_name;  /* atomic .qi writes:  the temp path this
                           stream is actually writing;  NULL normally */
    CHAR *qi_final_name;  /* the .qi path the temp is renamed to at close */
};

#define READ_MODE 0
#define WRITE_MODE 1
#define APPEND_MODE 2
#define SOCKET 3

#define STREAM_TYPE_BINARY 0
#define STREAM_TYPE_TEXT 1

#define STREAM_EOF_ACTION_ERROR 0
#define STREAM_EOF_ACTION_CODE 1
#define STREAM_EOF_ACTION_RESET 2

#define STREAM_AT_EOS 0
#define STREAM_PAST_EOS 1
#define STREAM_NOT_EOS 2

/* table of open files; 0 is always stdin, 1 is always stdout */
static struct ftab_ent file_table[MAXFILES];
static BPLONG file_tab_end = 0;  /* last used entry in file_table */

/* index of current input (output) stream in file_table */
static BPLONG in_file_i, out_file_i;

static int file_io_error(void);
static int check_output_error(FILE *fp);

/**********************************************************************/
void replace_str_char(char *buf, char och, char nch) {
    int i = 0;
    while (*(buf+i) != '\0') {
        if (*(buf+i) == och) {
            *(buf+i) = nch;
        }
        i++;
    }
}


/*
  monitor_in_file_i(char *str,int i){
  if (in_file_i>40){
  printf("%s %d in_file_i=%d\n",str,i,in_file_i);
  quit("strange in_file_i\n");
  }
  }
*/
int b_STREAM_IS_OPEN_c(BPLONG Index)
{
    DEREF(Index);
    Index = INTVAL(Index);
    if (Index < 0 || Index > file_tab_end) return BP_FALSE;
    if (file_table[Index].fdes == NULL) return BP_FALSE; else return BP_TRUE;
}

int b_STREAM_SET_TYPE_cc(BPLONG Index, BPLONG Type)
{
    DEREF(Index); DEREF(Type);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    file_table[Index].type = (BYTE)INTVAL(Type);
    return BP_TRUE;
}

int b_STREAM_SET_EOF_ACTION_cc(BPLONG Index, BPLONG Action)
{
    DEREF(Index); DEREF(Action);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    file_table[Index].eof_action = (BYTE)INTVAL(Action);
    return BP_TRUE;
}

int b_STREAM_ADD_ALIAS_cc(BPLONG Index, BPLONG Atom)
{
    BPLONG_PTR ptr;
    DEREF(Index); DEREF(Atom);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    ALLOCATE_FROM_PAREA(ptr, 2);
    if (ptr == NULL) {
        bp_exception = et_OUT_OF_MEMORY;
        return BP_ERROR;
    }
    FOLLOW(ptr) = Atom;
    FOLLOW(ptr+1) = file_table[Index].aliases;
    file_table[Index].aliases = ADDTAG(ptr, LST);
    return BP_TRUE;
}

int b_STREAM_UPDATE_EOS() {
    if (file_table[in_file_i].eos != STREAM_NOT_EOS &&
        file_table[in_file_i].eof_action == STREAM_EOF_ACTION_ERROR) {
        bp_exception = c_permission_error(et_INPUT, et_PAST_END_OF_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
    file_table[in_file_i].eos = STREAM_PAST_EOS;
    return BP_TRUE;
}

int b_STREAM_GET_FILE_NAME_cf(BPLONG Index, BPLONG Name)
{
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    ASSIGN_f_atom(Name, file_table[Index].name_atom);
    return BP_TRUE;
}

int b_STREAM_GET_MODE_cf(BPLONG Index, BPLONG Mode)
{
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    ASSIGN_f_atom(Mode, MAKEINT(file_table[Index].mode));
    return BP_TRUE;
}

int b_STREAM_GET_ALIASES_cf(BPLONG Index, BPLONG Aliases)
{
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    ASSIGN_f_atom(Aliases, file_table[Index].aliases);
    return BP_TRUE;
}

int b_STREAM_GET_EOS_cf(BPLONG Index, BPLONG Eos)
{
    BPLONG res;
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    if (Index == 0) {
        ASSIGN_f_atom(Eos, MAKEINT(STREAM_NOT_EOS));
        return BP_TRUE;
    }
    if (file_table[Index].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, c_stream_struct(Index));
        return BP_ERROR;
    }
    if (file_table[Index].mode != READ_MODE && file_table[Index].mode != SOCKET) return BP_FALSE;

    if (file_table[Index].eos == STREAM_NOT_EOS) {
        BPLONG n = getc(file_table[Index].fdes);
        if (n == EOF) {
            res = STREAM_AT_EOS;
        } else {
            res = STREAM_NOT_EOS;
        }
        ungetc(n, file_table[Index].fdes);
    } else {
        res = file_table[Index].eos;
    }
    ASSIGN_f_atom(Eos, MAKEINT(res));
    return BP_TRUE;
}

int b_STREAM_GET_EOF_ACTION_cf(BPLONG Index, BPLONG EofAction)
{
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    if (file_table[Index].mode != READ_MODE && file_table[Index].mode != SOCKET) return BP_FALSE;
    ASSIGN_f_atom(EofAction, MAKEINT(file_table[Index].eof_action));
    return BP_TRUE;
}

int b_STREAM_GET_TYPE_cf(BPLONG Index, BPLONG Type)
{
    DEREF(Index);
    Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    ASSIGN_f_atom(Type, MAKEINT(file_table[Index].type));
    return BP_TRUE;
}

int b_STREAM_CHECK_CURRENT_TEXT_INPUT() {

    if (file_table[in_file_i].type == STREAM_TYPE_TEXT) {
        return BP_TRUE;
    } else {
        bp_exception = c_permission_error(et_INPUT, et_BINARY_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
}

int b_STREAM_CHECK_CURRENT_TEXT_OUTPUT() {
    if (file_table[out_file_i].type == STREAM_TYPE_TEXT) {
        return BP_TRUE;
    } else {
        bp_exception = c_permission_error(et_OUTPUT, et_BINARY_STREAM, c_stream_struct(out_file_i));
        return BP_ERROR;
    }
}

/**********************************************************************/
void bp_trim_trailing_zeros(char *loc_bp_buf)
{
    BPLONG len;

    len = strlen(loc_bp_buf)-1;
    while (loc_bp_buf[len] == '0') len--;

    if (loc_bp_buf[len] == '.') {loc_bp_buf[++len] = '0';}
    loc_bp_buf[len+1] = '\0';

}

void bp_write_insert_dot_zero_if_needed(char *loc_bp_buf)
{
    int i, j, dot_found, len, e_index;
    char c;
    dot_found = 0;
    e_index = 0;
    len = strlen(loc_bp_buf);

    for (i = 0; i < len; i++) {
        c = loc_bp_buf[i];
        if (c == '.') dot_found = 1;
        if (c == 'e') {
            e_index = i;
            break;
        }
    }
    if (e_index != 0) {
        if (dot_found == 0) {
            for (j = len; j >= e_index; j--) {
                loc_bp_buf[j+2] = loc_bp_buf[j];
            }
            loc_bp_buf[e_index] = '.';
            loc_bp_buf[e_index+1] = '0';
        }
    } else {
        if (dot_found == 0) {
            loc_bp_buf[len] = '.';
            loc_bp_buf[len+1] = '0';
            loc_bp_buf[len+2] = '\0';
        }
    }
}

/* Format a float for output into buf (at least 400 bytes).
 * Short values keep the familiar fixed-point form ("0.1", "1234567.5") as
 * long as it denotes the same number as the 15-significant-digit form;
 * otherwise the %.15g form is used ("123456.789", "1.0e-20").  15 digits is
 * the most a double always carries, so representation noise such as
 * 0.30000000000000004 still prints as 0.3. */
static void bp_format_double(char *buf, double d)
{
    char fixed[400];

    snprintf(fixed, sizeof(fixed), "%.15f", d);
    bp_trim_trailing_zeros(fixed);
    if (!isfinite(d)) {  /* inf, nan: unchanged */
        strcpy(buf, fixed);
        return;
    }
    snprintf(buf, 64, "%.15g", d);
    if (strlen(fixed) < 10 && strtod(fixed, NULL) == strtod(buf, NULL)) {
        strcpy(buf, fixed);
        return;
    }
    bp_write_insert_dot_zero_if_needed(buf);
}

/* Number of characters in the first len bytes of a UTF-8 string. */
static BPLONG utf8_char_count(const char *s, BPLONG len)
{
    BPLONG i, n = 0;
    for (i = 0; i < len; i++) {
        if (((unsigned char)s[i] & 0xc0) != 0x80) n++;
    }
    return n;
}

void bp_write_double(BPLONG op)
{
    bp_format_double(bp_buf, floatval(op));
    fprintf(curr_out, "%s", bp_buf);
}

int bp_write_double_update_pos(BPLONG op)
{
    double d;
    BPLONG len;

    d = floatval(op);
    bp_format_double(bp_buf, d);
    len = strlen(bp_buf);
    line_position += len;
    if (format_output_dest == 0) {
        fputs(bp_buf, curr_out);
        fflush(curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf);
        chars_pool_index += len;
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int bp_write_bigint(BPLONG op)
{
    int i = bp_write_bigint_to_str(op, bp_buf, MAX_STR_LEN);
    if (i == BP_ERROR) return BP_ERROR;
    fputs(bp_buf+i, curr_out);
    return check_output_error(curr_out);
}


int bp_write_bigint_update_pos(BPLONG op)
{
    int i, len;

    i = bp_write_bigint_to_str(op, bp_buf, MAX_STR_LEN);
    if (i == BP_ERROR) return BP_ERROR;
    len = strlen(bp_buf+i);
    line_position += len;
    if (format_output_dest == 0) {
        fputs(bp_buf+i, curr_out);
        fflush(curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf+i);
        chars_pool_index += len;
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

#ifdef PICAT
int check_file_term(BPLONG term)
{
    DEREF(term);
    if (ISATOM(term) || b_IS_STRING_c(term)) {
        return BP_TRUE;
    } else {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
}
#else
int check_file_term(BPLONG term)
{
    SYM_REC_PTR sym_ptr;

    DEREF(term);
    if (!ISATOM(term)) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    return BP_TRUE;
}
#endif

/* Return NULL on failure; never modify environment storage. */
char *expand_file_name(char *s1) {
    const char *prefix = "", *suffix = s1;
    size_t prefix_len = 0, suffix_len, len;

    if (*s1 == '~') {
        const char *slash = strchr(s1, '/');
#ifdef WIN32
        const char *backslash = strchr(s1, '\\');
        if (backslash != NULL && (slash == NULL || backslash < slash)) slash = backslash;
#endif
        size_t user_len = slash == NULL ? strlen(s1+1) : (size_t)(slash-s1-1);
        if (user_len == 0) {
            prefix = getenv("HOME");
#ifdef WIN32
            if (prefix == NULL) prefix = getenv("USERPROFILE");
#else
            if (prefix == NULL) {
                struct passwd *pw = getpwuid(getuid());
                if (pw != NULL) prefix = pw->pw_dir;
            }
#endif
        } else {
#ifndef WIN32
            char user[MAX_FILE_NAME_LEN];
            struct passwd *pw;
            if (user_len >= sizeof(user)) {
                bp_exception = et_STRING_TOO_LONG;
                return NULL;
            }
            memcpy(user, s1+1, user_len);
            user[user_len] = '\0';
            pw = getpwnam(user);
            prefix = pw == NULL ? NULL : pw->pw_dir;
#else
            prefix = NULL;  /* Windows has no POSIX account-home lookup. */
#endif
        }
        if (prefix == NULL || *prefix == '\0') {
            bp_exception = illegal_arguments;
            return NULL;
        }
        prefix_len = strlen(prefix);
        suffix = slash == NULL ? "" : slash;
    }
    suffix_len = strlen(suffix);
    if (prefix_len >= sizeof(full_file_name) ||
        suffix_len >= sizeof(full_file_name)-prefix_len) {
        bp_exception = et_STRING_TOO_LONG;
        return NULL;
    }
    memcpy(full_file_name, prefix, prefix_len);
    memcpy(full_file_name+prefix_len, suffix, suffix_len+1);
    len = prefix_len+suffix_len;
    if (len > 1 && (full_file_name[len-1] == '/' || full_file_name[len-1] == '\\')) {
#ifdef WIN32
        if (!(len == 3 && full_file_name[1] == ':'))
#endif
            full_file_name[len-1] = '\0';
    }
    return full_file_name;
}

/* PICATPATH fallback for read-only lookups.  A bare relative name
   (no directory part) that is not present in the CWD is searched, in
   order, in the colon-separated directories of the full path list
   (PICATPATH_LIST, falling back to PICATPATH).  The compiled standard
   library also builds path-qualified names by prefixing PICATPATH —
   which init.c normalizes to the FIRST list component for a
   multipath value — as if it were one directory, and it prefixes
   include names with the top-level file's directory;  such misses
   are retried with every directory component (respectively:  the
   basename tried in every directory).  Names that exist where
   asked, or that do not match those shapes, are left untouched;
   write/append opens never call this. */
static int picatpath_read_fallback(void)
{
    static CHAR pp_copy[MAX_FILE_NAME_LEN];
    static CHAR cand[MAX_FILE_NAME_LEN];
    static CHAR suffix[MAX_FILE_NAME_LEN];
    CHAR *p, *q;
    const char *pp;
    size_t suffix_len;

    pp = getenv("PICATPATH_LIST");
    if (pp == NULL)
        pp = getenv("PICATPATH");
    if (pp == NULL)
        return 0;

    if (strchr(full_file_name, '/') == NULL) {
        if (sys_access(full_file_name, F_OK) == 0)
            return 0;
        strcpy(suffix, full_file_name);
    } else {
        size_t listlen = strlen(pp);
        const char *colon = strchr(pp, ':');
        size_t plen = (colon != NULL) ? (size_t)(colon - pp) : listlen;
        size_t prefix_len;
        const char *rest;
        if (strncmp(full_file_name, pp, listlen) == 0
            && full_file_name[listlen] == '/')
            prefix_len = listlen;      /* whole-list literal prefix (old shape) */
        else if (strncmp(full_file_name, pp, plen) == 0
            && full_file_name[plen] == '/')
            prefix_len = plen;         /* first-component prefix (shape after
                                          the init.c normalization)  */
        else if (full_file_name[0] != '/') {
            /* include shape  "<dir-of-main-file>/<file>":  the bytecode
               prefixes include names with the top-level file's directory
               rather than with a PICATPATH dir;  retry the basename in
               each PICATPATH dir. */
            const char *sl = strrchr(full_file_name, '/');
            if (sl == full_file_name || *(sl + 1) == '\0')
                return 0;
            strcpy(suffix, sl + 1);
            goto walk;
        } else {
            /* absolute include shape:  with the top-level file passed by
               an ABSOLUTE path the bytecode prefixes include names with
               its directory,  giving an absolute candidate that misses
               whenever the included file lives in a PICATPATH dir.  The
               old policy left it untouched,  so the include failed,  the
               compiler finished the module WITHOUT the included file's
               definitions,  and the partial .qi written on the normal
               told/0 finish shadowed the real source forever (the
               302-byte cp2.qi stub incident).  Retry the basename in
               each PICATPATH dir,  restricted to module sources (.pi)
               and compiled modules (.qc) so a missing absolute DATA file
               is never silently substituted. */
            size_t flen2;
            const char *sl;
            if (sys_access(full_file_name, F_OK) == 0)
                return 0;              /* found as asked */
            flen2 = strlen(full_file_name);
            if (flen2 <= 3 ||
                (strcmp(full_file_name + flen2 - 3, ".pi") != 0 &&
                 strcmp(full_file_name + flen2 - 3, ".qc") != 0))
                return 0;              /* not a module name:  leave as is */
            sl = strrchr(full_file_name, '/');
            if (sl == full_file_name || *(sl + 1) == '\0')
                return 0;
            strcpy(suffix, sl + 1);
            goto walk;
        }
        if (sys_access(full_file_name, F_OK) == 0)
            return 0;              /* found as asked */
        rest = full_file_name + prefix_len + 1;
        if (strchr(rest, '/') != NULL)
            return 0;              /* nested subdir:  leave as is */
        strcpy(suffix, rest);
    }
walk:
    suffix_len = strlen(suffix);
    strncpy(pp_copy, pp, MAX_FILE_NAME_LEN - 1);
    pp_copy[MAX_FILE_NAME_LEN - 1] = '\0';
    for (p = pp_copy; *p != '\0'; ) {
        q = p;
        while (*q != '\0' && *q != ':')
            q++;
        {
            int delim = (*q == ':');
            *q = '\0';
        if (*p != '\0' && strlen(p) + 1 + suffix_len < MAX_FILE_NAME_LEN) {
            strcpy(cand, p);
            strcat(cand, "/");
            strcat(cand, suffix);
            if (sys_access(cand, F_OK) == 0) {
                strcpy(full_file_name, cand);
                return 1;
            }
        }
        p = delim ? q + 1 : q;
        }
    }
    return 0;
}

/* Exported retry for callers that open names built by the compiled-in
   standard library outside the file-open paths above (currently
   c_GET_MODULE_SIGNATURE_cf in loader.c, which fopens the import name
   directly and so never saw the fallback).  The stdlib prefixes
   include names with the top-level file's directory when the main file
   is passed by a relative path with a directory part;  when such a name
   misses, re-resolve it with the same policy as picatpath_read_fallback:
   on success *fname is rewritten in place and 1 is returned. */
int picatpath_try_resolve(CHAR *fname)
{
    if (strlen(fname) >= MAX_FILE_NAME_LEN)
        return 0;
    strcpy(full_file_name, fname);
    if (!picatpath_read_fallback())
        return 0;
    strcpy(fname, full_file_name);
    return 1;
}

char *get_file_name(BPLONG op) {
    CHAR s1[MAX_STR_LEN];

    DEREF(op);
    if (check_file_term(op) != BP_TRUE) return NULL;
    if (pp_str_to_c_str(op, s1, sizeof(s1)) == BP_ERROR) return NULL;
    return expand_file_name(s1);
}

static int file_io_error(void) {
    bp_exception = permission_error;
    return BP_ERROR;
}

static int check_output_error(FILE *fp) {
    return ferror(fp) ? file_io_error() : BP_TRUE;
}

/* Copy bytes without invoking a shell, and report delayed output errors too. */
static int copy_file_data(FILE *src, FILE *dest) {
    int c;
    while ((c = getc(src)) != EOF) {
        if (putc(c, dest) == EOF) return file_io_error();
    }
    if (ferror(src)) return file_io_error();
    if (fflush(dest) == EOF) return file_io_error();
    return BP_TRUE;
}

void bp_write_pname(CHAR_PTR name_ptr)
{
    fputs(name_ptr, curr_out);
    fflush(curr_out);
}

int bp_write_pname_update_pos(CHAR_PTR name_ptr, BPLONG length)
{
    line_position += utf8_char_count(name_ptr, length);  /* columns, not bytes */
    if (format_output_dest == 0) {
        fputs(name_ptr, curr_out);
        fflush(curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(length);
        strcpy((chars_pool+chars_pool_index), name_ptr);
        chars_pool_index += length;
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int graphic_char(char ch)
{
    switch (ch) {
    case '/':
    case '.':
    case '#':
    case '$':
    case '&':
    case '*':
    case '+':
    case '-':
    case ':':
    case '<':
    case '=':
    case '>':
    case '?':
    case '@':
    case '^':
    case '~':
    case '\\':
        return 1;
    default: return 0;
    }
}

int single_quote_needed(CHAR_PTR name_ptr, BPLONG length)
{
    CHAR ch;
    BPLONG i;

    /*  printf("single_quote_needed? %s\n",name_ptr);*/

    ch = *name_ptr;
    if (ch >= 'a' && ch <= 'z') {
        for (i = 1; i < length; i++) {
            ch = *(name_ptr+i);
            if (!((ch >= '0' && ch <= '9') ||
                  (ch >= 'A' && ch <= 'Z') ||
                  (ch == '_') ||
                  (ch >= 'a' && ch <= 'z')))
                return 1;
        }
        return 0;
    }
    return 1;
}

/* copy the str to buf, adding quotes when necessary */
int strcpy_add_quote(CHAR_PTR buf, CHAR_PTR str, BPLONG len)
{
    int i, new_len = len+2;
    *buf++ = '\'';
    for (i = 1; i <= len; ++i) {
        switch (*str) {
        case '\'':
        case '\\': *buf++ = '\\'; *buf++ = *str; new_len += 2; break;
        case '\a': *buf++ = '\\'; *buf++ = 'a'; new_len += 2; break;
        case '\b': *buf++ = '\\'; *buf++ = 'b'; new_len += 2; break;
        case '\r': *buf++ = '\\'; *buf++ = 'r'; new_len += 2; break;
        case '\f': *buf++ = '\\'; *buf++ = 'f'; new_len += 2; break;
        case '\t': *buf++ = '\\'; *buf++ = 't'; new_len += 2; break;
        case '\n': *buf++ = '\\'; *buf++ = 'n'; new_len += 2; break;
        case '\v': *buf++ = '\\'; *buf++ = 'v'; new_len += 2; break;
        default: *buf++ = *str;
        }
        str++;
    }
    *buf++ = '\'';
    *buf = '\0';
    return new_len;
}

int bp_write_qname_to_bp_buf(CHAR_PTR name_ptr, UW16 length)
{
    size_t i, used = 0;
    int quoted = single_quote_needed(name_ptr, length);

    if (!quoted) {
        if (length >= sizeof(bp_buf)) goto too_long;
        memcpy(bp_buf, name_ptr, length);
        bp_buf[length] = '\0';
        return BP_TRUE;
    }
    bp_buf[used++] = '\'';
    for (i = 0; i < length; i++) {
        char c = name_ptr[i], escaped = 0;
        switch (c) {
        case '\'': case '\\': escaped = c; break;
        case '\a': escaped = 'a'; break;
        case '\b': escaped = 'b'; break;
        case '\r': escaped = 'r'; break;
        case '\f': escaped = 'f'; break;
        case '\t': escaped = 't'; break;
        case '\n': escaped = 'n'; break;
        case '\v': escaped = 'v'; break;
        }
        /* Reserve the closing quote and terminator before every write. */
        if (used + (escaped ? 2 : 1) + 2 > sizeof(bp_buf)) goto too_long;
        if (escaped) {
            bp_buf[used++] = '\\';
            bp_buf[used++] = escaped;
        } else {
            bp_buf[used++] = c;
        }
    }
    bp_buf[used++] = '\'';
    bp_buf[used] = '\0';
    return BP_TRUE;

too_long:
    bp_exception = et_STRING_TOO_LONG;
    return BP_ERROR;
}

int bp_write_qname(CHAR_PTR name_ptr, BPLONG length)
{
    if (length < 0 || length > USHRT_MAX) {
        bp_exception = et_STRING_TOO_LONG;
        return BP_ERROR;
    }
    if (bp_write_qname_to_bp_buf(name_ptr, (UW16)length) == BP_ERROR) return BP_ERROR;
    if (fputs(bp_buf, curr_out) == EOF || fflush(curr_out) == EOF) return file_io_error();
    return BP_TRUE;
}

int bp_write_qname_update_pos(CHAR_PTR name_ptr, BPLONG length)
{
    BPLONG len;

    if (length < 0 || length > USHRT_MAX) {
        bp_exception = et_STRING_TOO_LONG;
        return BP_ERROR;
    }
    if (bp_write_qname_to_bp_buf(name_ptr, (UW16)length) == BP_ERROR) return BP_ERROR;
    len = strlen(bp_buf);
    line_position += utf8_char_count(bp_buf, len);  /* columns, not bytes */
    if (format_output_dest == 0) {
        fputs(bp_buf, curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf);
        chars_pool_index += len;
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}


int bp_write_var_update_pos(BPLONG op)
{
    BPLONG len;

    sprintf(bp_buf, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);
    len = strlen(bp_buf);
    line_position += len;
    if (format_output_dest == 0) {
        fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf);
        chars_pool_index += len;
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int bp_write_domain_update_pos(BPLONG_PTR dv_ptr)
{
    BPLONG i, first, last;
    BPLONG low, high;

    first = DV_first(dv_ptr);
    last = DV_last(dv_ptr);

    bp_write_char_update_pos(':'); bp_write_char_update_pos(':'); bp_write_char_update_pos('[');
    if (IS_IT_DOMAIN(dv_ptr)) {
        bp_write_int_update_pos(first);
        bp_write_char_update_pos('.');
        bp_write_char_update_pos('.');
        bp_write_int_update_pos(last);
        return bp_write_char_update_pos(']');
    } else {
        low = first;
        i = first+1;
        while (i < last) {
            while(i < last && dm_true(dv_ptr, i)) i++;
            if (i == last) break;
            high = i-1;
            if (low == high) {
                bp_write_int_update_pos(low);
            } else {
                bp_write_int_update_pos(low);
                bp_write_char_update_pos('.');
                bp_write_char_update_pos('.');
                bp_write_int_update_pos(high);
            }
            bp_write_char_update_pos(',');
            i++;
            while (!dm_true(dv_ptr, i) && i < last) i++;
            low = i;
        }
        high = last;
        if (low == high) {
            bp_write_int_update_pos(low);
        } else {
            bp_write_int_update_pos(low);
            bp_write_char_update_pos('.');
            bp_write_char_update_pos('.');
            bp_write_int_update_pos(high);
        }
        return bp_write_char_update_pos(']');
    }
}

int bp_write_suspvar_update_pos(BPLONG op)
{
    BPLONG len;
    BPLONG_PTR dv_ptr;

    dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
    sprintf(bp_buf, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);
    len = strlen(bp_buf);
    line_position += len;
    if (format_output_dest == 0) {
        fprintf(curr_out, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf);
        chars_pool_index += len;
    }
    if (!IS_UN_DOMAIN(dv_ptr))
        return bp_write_domain_update_pos(dv_ptr);

    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}



/* op is untagged */
int bp_write_int_update_pos(BPLONG op)
{
    BPLONG len;

    sprintf(bp_buf, BPLONG_FMT_STR, op);
    len = strlen(bp_buf);
    line_position += len;
    if (format_output_dest == 0) {
        fprintf(curr_out, BPLONG_FMT_STR, op);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        strcpy((chars_pool+chars_pool_index), bp_buf);
        chars_pool_index += len;
    }

    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int bp_write_char_update_pos(char c)
{
    line_position++;
    if (format_output_dest == 0) {
        putc(c, curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(1);
        chars_pool[chars_pool_index++] = c;
    }

    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int get_file_index(BPLONG cword, BPLONG mode)
{
    int i;

    for (i = 0; i <= file_tab_end; i++) {
        if (file_table[i].name_atom == cword && file_table[i].fdes != NULL)
            if (mode == file_table[i].mode ||
                (mode == APPEND_MODE && file_table[i].mode == WRITE_MODE) ||
                (mode == WRITE_MODE && file_table[i].mode == APPEND_MODE) ||
                file_table[i].mode == SOCKET)
                return i;
    }
    return -1L;
}

int next_file_index()
{
    int i;

    for (i = 3; i <= file_tab_end; i++)
        if (file_table[i].fdes == NULL) return i;
    if (file_tab_end >= MAXFILES-1) {
        return -1L;
    }
    file_tab_end++;
    return file_tab_end;
}

void release_file_index(int i)
{
    file_table[i].fdes = NULL;
    file_table[i].name_atom = nil_sym;
    file_table[i].aliases = nil_sym;
    if (file_table[i].qi_tmp_name != NULL) {
        /* closed without b_CLOSE_c (the compile releases its output
           stream through this path,  not through close/1):  the
           compile wrote what it wrote -- rename the temp into place,
           mirroring the un-redirected behavior (whatever the compile
           produced is what lands in the .qi).  The rename stays
           atomic:  readers only ever see a complete file. */
        rename(file_table[i].qi_tmp_name, file_table[i].qi_final_name);
        free(file_table[i].qi_tmp_name);
        free(file_table[i].qi_final_name);
        file_table[i].qi_tmp_name = NULL;
        file_table[i].qi_final_name = NULL;
    }
}

/*
  %   Context = 0b000 for alpha
  %   Context = 0b001 for quote
  %   Context = 0b010 for other
  %   Context = 0b100 for punct
*/
int b_ATOM_MODE_cf(BPLONG op1, BPLONG op2)
{
    SYM_REC_PTR sym_ptr;
    BPLONG i, length;
    char ch, *name_ptr;
    BPLONG_PTR top;
    int atom_mode = 0;

    DEREF(op1);
    sym_ptr = GET_SYM_REC(op1);
    length = GET_LENGTH(sym_ptr);
    name_ptr = GET_NAME(sym_ptr);

    ch = *name_ptr;
    switch (ch) {
    case '/': if (length >= 2 && *(name_ptr+1) == '*') atom_mode = 1; else atom_mode = 2; break;
    case '.': if (ch == '.' && length == 1) atom_mode = 1; else atom_mode = 2; break;
    case '#':
    case '$':
    case '&':
    case '*':
    case '+':
    case '-':
    case ':':
    case '<':
    case '=':
    case '>':
    case '?':
    case '@':
    case '^':
    case '~':
    case '\\':
    {for (i = 1; i < length; i++) {
                if (!graphic_char(*(name_ptr+i))) {atom_mode = 1; goto atom_mode_end;}
            };
            atom_mode = 2;
            break;
    }

    case '[':
        if (length == 2 && *(name_ptr+1) == ']') atom_mode = 2; else atom_mode = 1;
        break;

    case '{':
        if (length == 2 && *(name_ptr+1) == '}') atom_mode = 2; else atom_mode = 1;
        break;

    default:
        if (ch >= 'a' && ch <= 'z') {
            for (i = 1; i < length; i++) {
                ch = *(name_ptr+i);
                if (!((ch >= '0' && ch <= '9') ||
                      (ch >= 'A' && ch <= 'Z') ||
                      (ch == '_') ||
                      (ch >= 'a' && ch <= 'z'))) {
                    atom_mode = 1;
                    goto atom_mode_end;
                }
            }
        } else {
            atom_mode = 1;
        }
    }

atom_mode_end:
    ASSIGN_f_atom(op2, MAKEINT(atom_mode));
    return BP_TRUE;
}


int b_NORMAL_ATOM_c(BPLONG op)
{
    SYM_REC_PTR sym_ptr;
    BPLONG length;
    char *name_ptr;
    BPLONG_PTR top;

    DEREF(op);
    sym_ptr = GET_SYM_REC(op);
    length = GET_LENGTH(sym_ptr);
    name_ptr = GET_NAME(sym_ptr);

    if (single_quote_needed(name_ptr, length)) return BP_FALSE;
    return BP_TRUE;
}

int b_WRITENAME_c(BPLONG op)
{
    BPLONG_PTR top, dv_ptr;
    /*
      if (file_table[out_file_i].type==STREAM_TYPE_BINARY){
      bp_exception = c_permission_error(et_OUTPUT,et_BINARY_STREAM,c_stream_struct(out_file_i));
      return BP_ERROR;
      }
    */
    SWITCH_OP(op, writename_1,
              {fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      bp_write_pname(GET_NAME(sym_ptr));
                  } else {
                      op = INTVAL(op);
                      fprintf(curr_out, BPLONG_FMT_STR, op);
                  }
              },
              {fprintf(curr_out, ".");},
              {
                  if (IS_FLOAT_PSC(op)) {
                      bp_write_double(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint(op);
                  } else {
                      sym_ptr = GET_STR_SYM_REC(op);
                      bp_write_pname(GET_NAME(sym_ptr));
                  }
              },
              {
                  dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
                  fprintf(curr_out, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);
                  if (!IS_UN_DOMAIN(dv_ptr))
                      print_domain(dv_ptr);});

    return BP_TRUE;
}

/* output to curr_out if output_dest==0, and chars_pool if output_dest==1 */
int c_format_set_dest() {
    BPLONG op;

    op = ARG(1, 1);
    DEREF(op);
    format_output_dest = INTVAL(op);
    if (format_output_dest == 1) {
        chars_pool_index = 0;
    }
    return BP_TRUE;
}

int c_format_get_line_pos() {
    BPLONG op;

    op = ARG(1, 1);
    return unify(op, MAKEINT(line_position));
}

int c_format_retrieve_codes() {
    BPLONG Codes, CodesR;

    Codes = ARG(1, 2);
    CodesR = ARG(2, 2);
    if (chars_pool_index > 0) {
        /* chars_pool holds UTF-8 bytes; return character codes, not bytes */
        BPLONG lst0 = ADDTAG(heap_top, LST);
        BPLONG_PTR tail_ptr = NULL;
        int i = 0, n = chars_pool_index;

        while (i < n) {
            int c = (unsigned char)chars_pool[i], len = 1, code = c, k;
            if (c >= 0x80) {
                len = (c >= 0xc2 && c <= 0xdf) ? 2 : (c >= 0xe0 && c <= 0xef) ? 3 :
                    (c >= 0xf0 && c <= 0xf4) ? 4 : 0;
                if (len == 0 || i + len > n) {
                    len = 1;
                    code = 0xfffd;
                } else {
                    code = c & (len == 2 ? 0x1f : len == 3 ? 0x0f : 0x07);
                    for (k = 1; k < len; k++) {
                        int next = (unsigned char)chars_pool[i+k];
                        if ((next & 0xc0) != 0x80) break;
                        code = (code << 6) | (next & 0x3f);
                    }
                    if (k < len) {  /* truncated sequence: replace one byte */
                        len = 1;
                        code = 0xfffd;
                    }
                }
            }
            i += len;
            if (tail_ptr != NULL) FOLLOW(tail_ptr) = ADDTAG(heap_top, LST);
            FOLLOW(heap_top) = MAKEINT(code);
            tail_ptr = heap_top+1;
            heap_top += 2;
            LOCAL_OVERFLOW_CHECK("format_to_codes");
        }
        FOLLOW(tail_ptr) = (BPLONG)tail_ptr;  /* open tail */
        unify(Codes, lst0);
        unify(CodesR, (BPLONG)tail_ptr);
        return BP_TRUE;
    } else {
        return unify(Codes, CodesR);
    }
}

int c_fmt_writename() {
    BPLONG op;
    BPLONG_PTR top;

    op = ARG(1, 1);

    SWITCH_OP(op, writename_update_pos1,
              {bp_write_var_update_pos(op);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_pname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      return bp_write_int_update_pos(INTVAL(op));
                  }
              },
              {return bp_write_char_update_pos('.');},
              {
                  if (IS_FLOAT_PSC(op)) {
                      return bp_write_double_update_pos(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint_update_pos(op);
                  } else {
                      sym_ptr = GET_STR_SYM_REC(op);
                      return bp_write_pname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  }
              },
              {return bp_write_suspvar_update_pos(op);});

    return BP_TRUE;
}

int b_WRITE_QUICK_c(BPLONG op)
{
    BPLONG_PTR dv_ptr;
    BPLONG_PTR top;

    if (file_table[out_file_i].type == STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_OUTPUT, et_BINARY_STREAM, c_stream_struct(out_file_i));
        return BP_ERROR;
    }
    SWITCH_OP(op, write_quick_1,
              {fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      bp_write_pname(GET_NAME(sym_ptr));
                  } else {
                      op = INTVAL(op);
                      fprintf(curr_out, BPLONG_FMT_STR, op);
                  }
              },
              {return BP_FALSE;},
              {
                  if (IS_FLOAT_PSC(op)) {
                      bp_write_double(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      BPLONG_PTR ptr;
                      BPLONG size;                                      
                      ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
                      size = FOLLOW(ptr+1); size = INTVAL(size);
                      if (size > 36) return BP_FALSE;
                      return bp_write_bigint(op);
                  } else if (cg_is_component(op)) {
                      cg_print_component(op);
                  } else return BP_FALSE;
              },
              {
                  dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
                  fprintf(curr_out, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);
                  if (!IS_UN_DOMAIN(dv_ptr))
                      print_domain(dv_ptr);});

    return check_output_error(curr_out);
}

int c_fmt_write_quick() {
    BPLONG op;
    BPLONG_PTR top;

    op = ARG(1, 1);
    SWITCH_OP(op, write_quick_1,
              {return bp_write_var_update_pos(op);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_pname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      return bp_write_int_update_pos(INTVAL(op));
                  }
              },
              {return BP_FALSE;},
              {if (IS_FLOAT_PSC(op)) {
                      return bp_write_double_update_pos(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint_update_pos(op);
                  } else if (cg_is_component(op)) {
                      cg_print_component(op);
                  } else return BP_FALSE;},
              {return bp_write_suspvar_update_pos(op);});

    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int b_WRITEQNAME_c(BPLONG op)
{
    BPLONG_PTR top;
    BPLONG_PTR dv_ptr;

    SWITCH_OP(op, writeqname_1,
              {fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_qname(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      op = INTVAL(op);
                      fprintf(curr_out, BPLONG_FMT_STR, op);
                  }
              },
              {fprintf(curr_out, ".");},
              {
                  if (IS_FLOAT_PSC(op)) {
                      bp_write_double(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint(op);
                  } else {
                      sym_ptr = GET_STR_SYM_REC(op);
                      return bp_write_qname(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  }
              },
              {dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
                  fprintf(curr_out, "_0" BPULONG_FMT_STR , (BPULONG)dv_ptr-(BPULONG)stack_low_addr);});
    return check_output_error(curr_out);
}

int c_fmt_writeqname() {
    BPLONG op;
    BPLONG_PTR top;

    op = ARG(1, 1);
    SWITCH_OP(op, writeqname_1,
              {return bp_write_var_update_pos(op);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_qname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      return bp_write_int_update_pos(INTVAL(op));
                  }
              },
              {return bp_write_char_update_pos('.');},
              {if (IS_FLOAT_PSC(op)) {
                      return bp_write_double_update_pos(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint_update_pos(op);
                  } else {
                      sym_ptr = GET_STR_SYM_REC(op);
                      return bp_write_qname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  }
              },
              {return bp_write_suspvar_update_pos(op);});
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int b_WRITEQ_QUICK_c(BPLONG op)
{
    BPLONG_PTR top;
    BPLONG_PTR dv_ptr;

    SWITCH_OP(op, writeqquick_1,
              {fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_qname(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      op = INTVAL(op);
                      fprintf(curr_out, BPLONG_FMT_STR, op);
                  }
              },
              {return BP_FALSE;},
              {
                  if (IS_FLOAT_PSC(op)) {
                      bp_write_double(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      BPLONG_PTR ptr;
                      BPLONG size;
                      ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
                      size = FOLLOW(ptr+1); size = INTVAL(size);
                      if (size > 36) return BP_FALSE;
                      return bp_write_bigint(op);
                  } else return BP_FALSE;
              },
              {dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
                  fprintf(curr_out, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);});
    return check_output_error(curr_out);
}

int c_fmt_writeq_quick() {
    BPLONG op;
    BPLONG_PTR top;

    op = ARG(1, 1);
    SWITCH_OP(op, writeqquick_1,
              {return bp_write_var_update_pos(op);},
              {
                  if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      return bp_write_qname_update_pos(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr));
                  } else {
                      return bp_write_int_update_pos(INTVAL(op));
                  }
              },
              {return BP_FALSE;},
              {if (IS_FLOAT_PSC(op))
                      return bp_write_double_update_pos(op);
                  else if (IS_BIGINT_PSC(op))
                      return bp_write_bigint_update_pos(op);
                  else return BP_FALSE;},
              {return bp_write_suspvar_update_pos(op);});
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int c_fmt_nl() {
    out_line_no++; line_position = 0;
    if (format_output_dest == 0) {
        putc('\n', curr_out);
        fflush(curr_out);
    } else {
        CHECK_CHARS_POOL_OVERFLOW(1);
        chars_pool[chars_pool_index++] = '\n';
    }
    return format_output_dest == 0 ? check_output_error(curr_out) : BP_TRUE;
}

int b_NL()
{
    putc('\n', curr_out);
    fflush(curr_out);
    return check_output_error(curr_out);
}

void write_space() {
    putc(' ', curr_out);
}


/* deprecated */
int b_PUT_BYTE_c(BPLONG op)
{
    BPLONG_PTR top;

    DEREF(op);
    if (ISREF(op)) {
        bp_exception = et_INSTANTIATION_ERROR;
        return BP_ERROR;
    }
    if (!ISINT(op)) {
        bp_exception = c_type_error(et_BYTE, op);
        return BP_ERROR;
    }
    op = INTVAL(op);
    if (op < 0 || op > 255) {
        bp_exception = c_type_error(et_BYTE, MAKEINT(op));
        return BP_ERROR;
    }
    if (file_table[out_file_i].type == STREAM_TYPE_TEXT) {
        bp_exception = c_permission_error(et_OUTPUT, et_TEXT_STREAM, c_stream_struct(out_file_i));
        return BP_ERROR;
    }
    putc(op, curr_out);

    return check_output_error(curr_out);
}

/* deprecated */
int b_PUT_CODE_c(BPLONG op)
{
    BPLONG_PTR top;

    DEREF(op);
    if (ISREF(op)) {
        bp_exception = et_INSTANTIATION_ERROR;
        return BP_ERROR;
    }
    if (!ISINT(op)) {
        bp_exception = c_type_error(et_INTEGER, op);
        return BP_ERROR;
    }
    op = INTVAL(op);
    if (file_table[out_file_i].type == STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_OUTPUT, et_BINARY_STREAM, c_stream_struct(out_file_i));
        return BP_ERROR;
    }
    if (b_put_char_code(curr_out, op) == BP_ERROR) return BP_ERROR;
    return check_output_error(curr_out);
}

int b_PUT_c(BPLONG op)
{
    BPLONG res;
    BPLONG_PTR top;

    DEREF(op);
    if (ISINT(op)) goto b_put;
    res = eval_arith(op);
    if (res == BP_ERROR || (!ISINT(res))) {
        bp_exception = c_type_error(et_INTEGER, res); return BP_ERROR;
    }
    op = res;
b_put:
    op = INTVAL(op);
    putc(op, curr_out);
    return check_output_error(curr_out);
}

int c_put_update_pos() {
    BPLONG op;
    BPLONG res;
    BPLONG_PTR top;

    op = ARG(1, 1);
    DEREF(op);
    if (ISINT(op)) goto b_put;
    res = eval_arith(op);
    if (res == BP_ERROR || (!ISINT(res))) {
        bp_exception = c_type_error(et_INTEGER, res); return BP_ERROR;
    }
    op = res;
b_put:
    op = INTVAL(op);
    if (op < 0 || op > 0x10ffff) {  /* not a character code */
        bp_exception = c_representation_error(et_CHARACTER_CODE);
        return BP_ERROR;
    }
    if (op == '\n') {
        line_position = 0;
    } else {
        line_position++;
    }
    if (format_output_dest == 0) {
        if (b_put_char_code(curr_out, op) == BP_ERROR) return BP_ERROR;
    } else {  /* store the code as UTF-8, like everything else in the pool */
        char s[5], *end = utf8_codepoint_to_str((int)op, s);
        CHECK_CHARS_POOL_OVERFLOW(end - s);
        memcpy(chars_pool+chars_pool_index, s, end - s);
        chars_pool_index += (int)(end - s);
    }
    return BP_TRUE;
}

int b_TAB_c(BPLONG op)
{
    register BPLONG_PTR top;
    BPLONG res;

    DEREF(op);
    if (ISINT(op)) goto b_tab;
    res = eval_arith(op);
    if (res == BP_ERROR || (!ISINT(res))) {
        bp_exception = c_type_error(et_INTEGER, res); return BP_ERROR;
    }
    op = res;
b_tab:
    op = INTVAL(op);
    if (op < 0)
        return 1;
    line_position += op;
    for ( ; op > 0; op--)
        putc(' ', curr_out);

    return check_output_error(curr_out);
}

/* deprecated */
int b_GET_BYTE_f(BPLONG op)
{
    BPLONG n;
    BPLONG_PTR top;

    DEREF(op);
    if (file_table[in_file_i].type == STREAM_TYPE_TEXT) {
        bp_exception = c_permission_error(et_INPUT, et_TEXT_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
    n = getc(curr_in);

    if (n == EOF) {
        clearerr(curr_in);
        if (file_table[in_file_i].eos == STREAM_PAST_EOS &&
            file_table[in_file_i].eof_action == STREAM_EOF_ACTION_ERROR) {
            bp_exception = c_permission_error(et_INPUT, et_PAST_END_OF_STREAM, c_stream_struct(in_file_i));
            return BP_ERROR;
        };
        file_table[in_file_i].eos = STREAM_PAST_EOS;
    }

    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}

/* deprecated */
int b_GET_CODE_f(BPLONG op)
{
    BPLONG n;
    BPLONG_PTR top;

    DEREF(op);
    if (file_table[in_file_i].type == STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_INPUT, et_BINARY_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
    n = getc(curr_in);

    if (n == 0) {
        bp_exception = c_representation_error(et_CHARACTER);
        return BP_ERROR;
    }
    if (n == EOF) {
        clearerr(curr_in);
        if (file_table[in_file_i].eos == STREAM_PAST_EOS &&
            file_table[in_file_i].eof_action == STREAM_EOF_ACTION_ERROR) {
            bp_exception = c_permission_error(et_INPUT, et_PAST_END_OF_STREAM, c_stream_struct(in_file_i));
            return BP_ERROR;
        };
        file_table[in_file_i].eos = STREAM_PAST_EOS;
    }
    if (n & 0x80) {  /* leading byte of a utf8 char? */
        n = utf8_getc(curr_in, n);
    }

    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}

int b_GET0_f(BPLONG op)
{
    BPLONG n;

    n = getc(curr_in);

    if (n == EOF)
        clearerr(curr_in);

    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}

int c_GET0_terminal()
{
    BPLONG op, n;
    op = ARG(1, 1);
    if (picat_terminal != NULL){
        n = getc(picat_terminal);
        unify(op, MAKEINT(n));
        return 1;
    }
    unify(op, MAKEINT(10));
    return 1;  /* nothing is read */
}

/* Undo a peek of n bytes (bytes[0..n-1]) that started at file position pos.
 * Seeking back restores the stream exactly, including malformed input, and
 * avoids relying on more than one byte of ungetc() pushback, which C does
 * not guarantee.  Streams that cannot seek (terminals, pipes) fall back to
 * pushing the bytes back. */
static void peek_restore(FILE *fp, long pos, const char *bytes, int n)
{
    if (pos >= 0 && fseek(fp, pos, SEEK_SET) == 0) return;
    while (n > 0) {
        n--;
        ungetc((unsigned char)bytes[n], fp);
    }
}

/* deprecated */
int b_PEEK_BYTE_f(BPLONG op)
{
    BPLONG n;

    if (file_table[in_file_i].eos == STREAM_PAST_EOS &&
        file_table[in_file_i].eof_action == STREAM_EOF_ACTION_ERROR) {
        bp_exception = c_permission_error(et_INPUT, et_PAST_END_OF_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
    if (file_table[in_file_i].type != STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_INPUT, et_TEXT_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }

    n = getc(curr_in);

    if (n == EOF)
        clearerr(curr_in);
    else
        ungetc(n, curr_in);

    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}

/* deprecated */
int b_PEEK_CODE_f(BPLONG op)
{
    BPLONG n;
    long pos;

    if (file_table[in_file_i].eos == STREAM_PAST_EOS &&
        file_table[in_file_i].eof_action == STREAM_EOF_ACTION_ERROR) {
        bp_exception = c_permission_error(et_INPUT, et_PAST_END_OF_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }
    if (file_table[in_file_i].type != STREAM_TYPE_TEXT) {
        bp_exception = c_permission_error(et_INPUT, et_BINARY_STREAM, c_stream_struct(in_file_i));
        return BP_ERROR;
    }

    pos = ftell(curr_in);
    n = getc(curr_in);

    if (n == EOF) {
        clearerr(curr_in);
    } else if (n == 0) {
        bp_exception = c_representation_error(et_CHARACTER);
        return BP_ERROR;
    }

    if (n != EOF && (n & 0x80)) {  /* leading byte of a utf8 char? */
        char s[5], *ch_ptr;
        n = utf8_getc(curr_in, n);
        ch_ptr = utf8_codepoint_to_str(n, s);
        peek_restore(curr_in, pos, s, (int)(ch_ptr - s));
    } else if (n != EOF) {
        ungetc(n, curr_in);
    }
    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}


int c_UNGETC()
{
    BPLONG op;
    BPLONG_PTR top;

    op = ARG(1, 1);
    DEREF(op);
    lastc = INTVAL(op);
    return 1;
}

int b_GET_f(BPLONG op)
{
    BPLONG n;

    do {
        n = getc(curr_in);
    } while (n != EOF && (n <= 32 || n >= 127));
    if (n == EOF) {
        clearerr(curr_in);
    }

    ASSIGN_f_atom(op, MAKEINT(n));
    return 1;
}

int c_rm_file() {
    BPLONG op;

    op = ARG(1, 1);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;
    CHANGE_FILE_SEPARATOR(full_file_name);
    return (remove(full_file_name) == 0) ? BP_TRUE : BP_FALSE;
}

int c_cp_file() {
    char source[MAX_FILE_NAME_LEN], dest[MAX_FILE_NAME_LEN];
    const char *base;
    struct stat dest_stat;
#ifndef WIN32
    FILE *src, *dst;
    struct stat src_stat;
    int result, dest_fd;
#endif
    size_t len, base_len;

    if (get_file_name(ARG(1, 2)) == NULL) return BP_ERROR;
    strcpy(source, full_file_name);
    if (get_file_name(ARG(2, 2)) == NULL) return BP_ERROR;
    strcpy(dest, full_file_name);
    CHANGE_FILE_SEPARATOR(source);
    CHANGE_FILE_SEPARATOR(dest);
    if (stat(dest, &dest_stat) == 0 && S_ISDIR(dest_stat.st_mode)) {
#ifdef WIN32
        base = strrchr(source, '\\');
#else
        base = strrchr(source, '/');
#endif
        base = base == NULL ? source : base+1;
        len = strlen(dest);
        base_len = strlen(base);
        if (len+1+base_len >= sizeof(dest)) {
            bp_exception = et_STRING_TOO_LONG;
            return BP_ERROR;
        }
        dest[len++] = '/';
        memcpy(dest+len, base, base_len+1);
        CHANGE_FILE_SEPARATOR(dest);
    }
#ifdef WIN32
    return CopyFileA(source, dest, FALSE) ? BP_TRUE : file_io_error();
#else
    src = fopen(source, "rb");
    if (src == NULL) return file_io_error();
    if (fstat(fileno(src), &src_stat) != 0 || S_ISDIR(src_stat.st_mode)) {
        fclose(src);
        return file_io_error();
    }
    /* Preserve source permission bits for new files (subject to umask).
     * Compare the actual opened target before truncating it, including aliases
     * introduced between pathname lookup and open. */
    dest_fd = open(dest, O_WRONLY | O_CREAT, src_stat.st_mode & 0777);
    if (dest_fd < 0) {
        fclose(src);
        return file_io_error();
    }
    if (fstat(dest_fd, &dest_stat) != 0 ||
        (src_stat.st_dev == dest_stat.st_dev && src_stat.st_ino == dest_stat.st_ino) ||
        (S_ISREG(dest_stat.st_mode) && ftruncate(dest_fd, 0) != 0)) {
        close(dest_fd);
        fclose(src);
        return file_io_error();
    }
    dst = fdopen(dest_fd, "wb");
    if (dst == NULL) {
        close(dest_fd);
        fclose(src);
        return file_io_error();
    }
    result = copy_file_data(src, dst);
    if (fclose(src) == EOF) result = file_io_error();
    if (fclose(dst) == EOF) result = file_io_error();
    return result;
#endif
}


/* copy a file */
int c_CP_FILE_cc() {
    BPLONG FDIn, FDOut;
    FILE *in_fptr;
    FILE *out_fptr;
    BPLONG FDIndex;

    FDIn = ARG(1, 2);
    FDOut = ARG(2, 2);

    DEREF(FDIn); FDIndex = INTVAL(FDIn);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    DEREF(FDOut); FDIndex = INTVAL(FDOut);
    CHECK_FILE_INDEX(FDIndex);
    out_fptr = file_table[FDIndex].fdes;
    if (file_table[FDIndex].mode == 0) {
        bp_exception = output_stream_expected;
        return BP_ERROR;
    }
    return copy_file_data(in_fptr, out_fptr);
}

int b_SEE_c(BPLONG fop)
{
    register BPLONG_PTR top;
    BPLONG temp_in_file_i;

    DEREF(fop);
    file_table[in_file_i].lastc = lastc;
    file_table[in_file_i].line_no = curr_line_no;
    if (fop == user_word) {
        temp_in_file_i = 0;
    } else {
        temp_in_file_i = get_file_index(fop, READ_MODE);
    }
    if (temp_in_file_i < 0) {  /* not in table */
        if (get_file_name(fop) == NULL) return BP_ERROR;
        if (sys_access(full_file_name, F_OK) != 0)
            (void)picatpath_read_fallback();
        temp_in_file_i = next_file_index();
        if (temp_in_file_i < 0) {
            bp_exception = out_of_range; return BP_ERROR;
        }
#ifdef WIN32
        tempfile = fopen(full_file_name, "rb");
#else
        tempfile = fopen(full_file_name, "r");
#endif
        if (tempfile == NULL) {
            bp_exception = c_permission_error(et_OPEN, et_SOURCE_SINK, fop);
            return BP_ERROR;
        }
        in_file_i = temp_in_file_i;
        file_table[in_file_i].mode = READ_MODE;
        file_table[in_file_i].name_atom = fop;
        file_table[in_file_i].fdes = tempfile;
        file_table[in_file_i].type = STREAM_TYPE_TEXT;
        lastc = ' ';
        file_table[in_file_i].lastc = ' ';
        curr_line_no = 1;
        file_table[in_file_i].line_no = curr_line_no;
    } else {
        in_file_i = temp_in_file_i;  /* take it from table */

        lastc = file_table[in_file_i].lastc;
        curr_line_no = file_table[in_file_i].line_no;
    }
    curr_in = file_table[in_file_i].fdes;
    return 1;
}


int b_SEEN()
{
    int result = BP_TRUE;
    if (in_file_i >= 3) {
        if (fclose(curr_in) == EOF) result = file_io_error();
        release_file_index(in_file_i);
    }
    in_file_i = 0;  /* reset to user */
    curr_in = file_table[in_file_i].fdes;
    return result;
}

int b_SEEING_f(BPLONG temp)
{
    if (in_file_i == 0) {
        ASSIGN_f_atom(temp, user_word);
    } else {
        ASSIGN_f_atom(temp, file_table[in_file_i].name_atom);
    }
    return 1;
}

/* fop: file name */
/* sop: 0 -> open `w'-write; 1 -> open `a'-append */
int b_TELL_cc(BPLONG fop, BPLONG mode)
{

    BPLONG_PTR top;
    BPLONG temp_out_file_i;

    DEREF(fop); DEREF(mode);

    file_table[out_file_i].line_no = out_line_no;
    file_table[out_file_i].line_position = line_position;

    if (fop == user_word) {
        temp_out_file_i = 1;
    } else if (fop == user_error_word) {
        temp_out_file_i = 2;
    } else {
        temp_out_file_i = get_file_index(fop, WRITE_MODE);
    }

    if (temp_out_file_i < 0) {  /* not in table */
        CHAR *qi_tmp = NULL, *qi_final = NULL;
        if (get_file_name(fop) == NULL) return BP_ERROR;
        {
            /* Atomic .qi writes:  two concurrent picats compiling the
               same module would otherwise truncate and interleave the
               same .qi (a torn write -- a third picat loading the
               module reads a partial file),  and a reader racing a
               writer sees the half-written file.  A .qi is written to
               a unique temp and renamed into place at close:  rename
               is atomic on POSIX,  so readers only ever see a
               complete file and concurrent writers each produce one
               (the last rename wins).  A crash mid-write leaks the
               temp and leaves the previous complete .qi in place. */
            size_t flen = strlen(full_file_name);
            if (INTVAL(mode) != 1 && flen > 3 &&
                strcmp(full_file_name + flen - 3, ".qi") == 0) {
                qi_tmp = malloc(flen + 32);
                qi_final = malloc(flen + 1);
                if (qi_tmp == NULL || qi_final == NULL) {
                    free(qi_tmp); free(qi_final);
                    qi_tmp = NULL; qi_final = NULL;
                } else {
                    strcpy(qi_final, full_file_name);
                    sprintf(qi_tmp, "%s.tmp.%d", full_file_name, (int)getpid());
                    strcpy(full_file_name, qi_tmp);
                }
            }
        }
        temp_out_file_i = next_file_index();
        if (temp_out_file_i < 0) {
            bp_exception = out_of_range; return BP_ERROR;
        }
        if(INTVAL(mode) == 1)
#ifdef WIN32
            tempfile = fopen(full_file_name, "ab");
#else
        tempfile = fopen(full_file_name, "a");
#endif
        else
#ifdef WIN32
            tempfile = fopen(full_file_name, "wb");
#else
        tempfile = fopen(full_file_name, "w");
#endif
        if (tempfile == NULL) {
            free(qi_tmp); free(qi_final);
            bp_exception = c_permission_error(et_OPEN, et_SOURCE_SINK, fop);
            return BP_ERROR;
        }
        file_table[temp_out_file_i].mode = WRITE_MODE;
        file_table[temp_out_file_i].name_atom = fop;
        file_table[temp_out_file_i].fdes = tempfile;
        file_table[temp_out_file_i].type = STREAM_TYPE_TEXT;
        file_table[temp_out_file_i].qi_tmp_name = qi_tmp;
        file_table[temp_out_file_i].qi_final_name = qi_final;
        out_line_no = 0;
        line_position = 0;
    } else {
        out_line_no = file_table[temp_out_file_i].line_no;
        line_position = file_table[temp_out_file_i].line_position;
    }
    out_file_i = temp_out_file_i;
    curr_out = file_table[out_file_i].fdes;

    /*
      printf("out_file_i=%d\n",out_file_i);
      printf("stderr=%x, curr_out=%x file_table[2].fdes=%x\n",stderr,curr_out,file_table[2].fdes);
      if (curr_out==stderr) printf("stderr\n"); else printf("not stderr\n");
    */
    return 1;
}

int b_TOLD()
{
    int result = BP_TRUE;
    if (out_file_i >= 3) {
        if (fclose(file_table[out_file_i].fdes) == EOF) result = file_io_error();
        release_file_index(out_file_i);
    }
    out_file_i = 1;  /* reset to user */
    curr_out = file_table[out_file_i].fdes;
    return result;
}

int b_TELLING_f(BPLONG temp)  /* arg1: unified with the current out put file name */
{
    if (out_file_i == 1) {
        ASSIGN_f_atom(temp, user_word);
    } else {
        ASSIGN_f_atom(temp, file_table[out_file_i].name_atom);
    }
    return 1;
}

/* fop: file name */
/* sop: 0 -> read; 1 -> write; 2 -> append*/
int b_OPEN_ccf(BPLONG fop, BPLONG sop, BPLONG Index)
{
    register BPLONG_PTR top;
    BPLONG index, mode;
    CHAR *qi_tmp = NULL, *qi_final = NULL;

    DEREF(sop);
    DEREF(fop);
    mode = INTVAL(sop);
    if (get_file_name(fop) == NULL) return BP_ERROR;
    if (mode == READ_MODE && sys_access(full_file_name, mode) != 0) {
        if (!picatpath_read_fallback()) {
            bp_exception = c_existence_error(et_SOURCE_SINK, fop);
            return BP_ERROR;
        }
    }
    {
        /* atomic .qi writes (see b_TELL_cc):  the open/3-4 write path
           must redirect like tell does,  else a .qi written here
           truncates the file in place and a concurrent loader reads
           the partial bytecode. */
        size_t flen = strlen(full_file_name);
        if (mode == 1 && flen > 3 &&
            strcmp(full_file_name + flen - 3, ".qi") == 0) {
            qi_tmp = malloc(flen + 32);
            qi_final = malloc(flen + 1);
            if (qi_tmp == NULL || qi_final == NULL) {
                free(qi_tmp); free(qi_final);
                qi_tmp = NULL; qi_final = NULL;
            } else {
                strcpy(qi_final, full_file_name);
                sprintf(qi_tmp, "%s.tmp.%d", full_file_name, (int)getpid());
                strcpy(full_file_name, qi_tmp);
            }
        }
    }
    if (mode < READ_MODE || mode > APPEND_MODE) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    index = next_file_index();
    if (index < 0) {
        free(qi_tmp); free(qi_final);
        bp_exception = out_of_range; return BP_ERROR;
    }
    switch (mode) {
    case 0:
#ifdef WIN32
        tempfile = fopen(full_file_name, "rb");
#else
        tempfile = fopen(full_file_name, "r");
#endif
        break;
    case 1:
#ifdef WIN32
        tempfile = fopen(full_file_name, "wb");
#else
        tempfile = fopen(full_file_name, "w");
#endif
        break;
    case 2:
#ifdef WIN32
        tempfile = fopen(full_file_name, "ab");
#else
        tempfile = fopen(full_file_name, "a");
#endif
        break;
    default:
        bp_exception = illegal_arguments; return BP_ERROR;
    }
    if (!tempfile) {
        free(qi_tmp); free(qi_final);
        release_file_index(index);
        bp_exception = c_permission_error(et_OPEN, et_SOURCE_SINK, fop);
        return BP_ERROR;
    }
    file_table[index].mode = mode;
    file_table[index].name_atom = fop;
    file_table[index].fdes = tempfile;
    file_table[index].aliases = nil_sym;
    file_table[index].eos = STREAM_NOT_EOS;
    file_table[index].eof_action = STREAM_EOF_ACTION_ERROR;
    file_table[index].type = STREAM_TYPE_TEXT;  /* default type */
    file_table[index].qi_tmp_name = qi_tmp;
    file_table[index].qi_final_name = qi_final;

    /**/
    if (mode == 0) {
        file_table[index].line_no = 1;
        file_table[index].lastc = ' ';
    } else {
        file_table[index].line_no = 0;
        file_table[index].line_position = 0;
    }
    ASSIGN_f_atom(Index, MAKEINT(index));
    return 1;
}

/* this function is by Steve Branch */
int get_socket_fd(int index) {
#ifdef WIN32
    printf("get_socket_fd not supported for non-Linux platforms\n");
    return 0;
#else
#ifdef CYGWIN
    printf("get_socket_fd not supported for non-Linux platforms\n");
    return 0;
#else
#ifdef DARWIN
    printf("get_socket_fd not supported for non-Linux platforms\n");
    return 0;
#else
    return fileno(file_table[index].fdes);
#endif
#endif
#endif
}

/* this function is by Steve Branch */
int allocate_socket_file(FILE *file, char *name)
{
    int index;

    index = next_file_index();

    if (index > 0)
    {
        file_table[index].mode = SOCKET;
        file_table[index].name_atom = ADDTAG(insert_sym(name, strlen(name), 0), ATM);
        file_table[index].fdes = file;
        file_table[index].line_no = 0;
        file_table[index].line_position = 0;
        file_table[index].type = STREAM_TYPE_TEXT;
        file_table[index].eos = STREAM_NOT_EOS;
        file_table[index].eof_action = STREAM_EOF_ACTION_RESET;
    }

    return(index);
}

int b_CLOSE_c(BPLONG Index)
{
    BPLONG_PTR top;
    BPLONG i;
    int result = BP_TRUE;

    DEREF(Index);
    i = INTVAL(Index);
    CHECK_FILE_INDEX(i);
    if (i >= 3) {  /* not user, stderr */
        if (i >= MAXFILES || file_table[i].fdes == NULL) {
            return BP_FALSE;
        }
        if (fclose(file_table[i].fdes) == EOF) result = file_io_error();
        if (file_table[i].qi_tmp_name != NULL) {
            /* atomic .qi write:  the temp is complete -- rename it
               into place (rename is atomic on POSIX,  so readers only
               ever see a complete .qi and concurrent writers each
               produce one). */
            rename(file_table[i].qi_tmp_name, file_table[i].qi_final_name);
            free(file_table[i].qi_tmp_name);
            free(file_table[i].qi_final_name);
            file_table[i].qi_tmp_name = NULL;
            file_table[i].qi_final_name = NULL;
        }
        release_file_index(i);
        if (in_file_i == i) {
            in_file_i = 0;  /* reset to user */
            curr_in = file_table[in_file_i].fdes;
        }
        if (out_file_i == i) {
            out_file_i = 1;  /* reset to user */
            curr_out = file_table[out_file_i].fdes;
        }
        return result;
    }
    return 1;
}

void file_init() {
    BPLONG i;
    BPLONG_PTR ptr;

    user_sym_ptr = BP_NEW_SYM("user", 0);
    user_word = ADDTAG(user_sym_ptr, ATM);

    user_input_sym_ptr = BP_NEW_SYM("user_input", 0);
    user_input_word = ADDTAG(user_input_sym_ptr, ATM);

    user_output_sym_ptr = BP_NEW_SYM("user_output", 0);
    user_output_word = ADDTAG(user_output_sym_ptr, ATM);

    user_error_sym_ptr = BP_NEW_SYM("user_error", 0);
    user_error_word = ADDTAG(user_error_sym_ptr, ATM);

    file_table[0].mode = READ_MODE;
    file_table[0].name_atom = user_input_word;
    file_table[0].fdes = stdin;
    file_table[0].lastc = ' ';
    file_table[0].line_no = 1;
    file_table[0].type = STREAM_TYPE_TEXT;
    file_table[0].eos = STREAM_NOT_EOS;
    file_table[0].eof_action = STREAM_EOF_ACTION_RESET;

    ALLOCATE_FROM_PAREA(ptr, 2);  /* ptr==NULL not needed here */
    FOLLOW(ptr) = user_input_word;
    FOLLOW(ptr+1) = nil_sym;
    file_table[0].aliases = ADDTAG(ptr, LST);

    in_file_i = 0;
    curr_in = stdin;

    file_table[1].mode = APPEND_MODE;
    file_table[1].name_atom = user_output_word;
    file_table[1].fdes = stdout;
    file_table[1].line_no = 0;
    file_table[1].line_position = 0;
    file_table[1].type = STREAM_TYPE_TEXT;
    file_table[1].eos = STREAM_NOT_EOS;
    file_table[1].eof_action = STREAM_EOF_ACTION_RESET;


    ALLOCATE_FROM_PAREA(ptr, 2);  /* ptr==NULL not needed here */
    FOLLOW(ptr) = user_output_word;
    FOLLOW(ptr+1) = nil_sym;
    file_table[1].aliases = ADDTAG(ptr, LST);

    file_table[2].mode = APPEND_MODE;
    file_table[2].name_atom = user_error_word;
    file_table[2].fdes = stderr;
    file_table[2].line_no = 0;
    file_table[2].line_position = 0;
    file_table[2].type = STREAM_TYPE_TEXT;
    file_table[2].eos = STREAM_NOT_EOS;
    file_table[2].eof_action = STREAM_EOF_ACTION_RESET;


    ALLOCATE_FROM_PAREA(ptr, 2);  /* ptr==NULL not needed here */
    FOLLOW(ptr) = user_error_word;
    FOLLOW(ptr+1) = nil_sym;
    file_table[2].aliases = ADDTAG(ptr, LST);

    out_file_i = 1;
    curr_out = stdout;

    file_tab_end = 2;

    for (i = 3; i < MAXFILES; i++) {
        file_table[i].fdes = NULL;
        file_table[i].aliases = nil_sym;
    }
}

int b_ACCESS_ccf(BPLONG op1, BPLONG op2, BPLONG op3)
{
    BPLONG mode, r;
    register BPLONG_PTR top;

    DEREF(op1); DEREF(op2);

    if (check_file_term(op1) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op1) == NULL) return BP_ERROR;
    if (ISINT(op2)) {
        mode = INTVAL(op2);
    } else {
        bp_exception = c_type_error(et_INTEGER, op2); return BP_ERROR;
    };
    /* Ask the file system only: treating every IP-shaped name such as
       "1.2.3.4" as an existing socket made exists/1 report files that
       are not there, and nothing here opens sockets by such names. */
    r = sys_access(full_file_name, mode);
    if (r != 0 && mode == 0 && picatpath_read_fallback())
        r = sys_access(full_file_name, mode);
    ASSIGN_f_atom(op3, MAKEINT(r));
    return 1;
}

/* this function is by Steve Branch */
/* True if filename is a dotted-quad IPv4 address such as "127.0.0.1":
   exactly four parts of 1-3 digits, each at most 255. */
int socket_file_name(const char* filename)
{
    const char *p = filename;
    int parts = 0;

    while (1) {
        int digits = 0, value = 0;
        while (*p >= '0' && *p <= '9') {
            if (++digits > 3) return 0;
            value = value*10 + (*p++ - '0');
        }
        if (digits == 0 || value > 255) return 0;
        parts++;
        if (*p == '.' && parts < 4) {
            p++;
            continue;
        }
        return *p == '\0' && parts == 4;
    }
}

/*
  dev_t     st_dev     ID of device containing file
  ino_t     st_ino     file serial number
  mode_t    st_mode    mode of file (see below)
  nlink_t   st_nlink   number of links to the file
  uid_t     st_uid     user ID of file
  gid_t     st_gid     group ID of file
  dev_t     st_rdev    device ID (if file is character or block special)
  off_t     st_size    file size in bytes (if file is a regular file)
  time_t    st_atime   time of last access
  time_t    st_mtime   time of last data modification
  time_t    st_ctime   time of last status change
*/

#define STAT_SIZE 12

/* An unsigned value as a Picat integer, using a bigint when it does not fit
   in a small integer (e.g. 64-bit inode numbers). */
static BPLONG stat_uint_to_term(BPULONG v)
{
    BPLONG hi, lo, shift;
    if (v <= (BPULONG)BP_MAXINT_1W) return MAKEINT((BPLONG)v);
    hi = bp_int_to_bigint((BPLONG)(v >> 32));
    lo = bp_int_to_bigint((BPLONG)(v & 0xffffffffUL));
    shift = bp_int_to_bigint((BPLONG)1 << 32);
    hi = bp_mul_bigint_bigint(hi, shift);
    if (ISINT(hi)) hi = bp_int_to_bigint(INTVAL(hi));
    return bp_add_bigint_bigint(hi, lo);
}

int file_stat()
{
    struct stat buf;
    BPLONG bp_stat;
    BPLONG_PTR ptr;
    BPLONG op;

    op = ARG(1, 2);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;

    if (stat(full_file_name, &buf) == -1L) {
        if (!picatpath_read_fallback() || stat(full_file_name, &buf) == -1L) {
            bp_exception = file_does_not_exist;
            return -1L;
        }
    }
    {
        /* build any bigints first: they are allocated on the heap too */
        BPLONG dev = stat_uint_to_term((BPULONG)buf.st_dev);
        BPLONG ino = stat_uint_to_term((BPULONG)buf.st_ino);
        BPLONG rdev = stat_uint_to_term((BPULONG)buf.st_rdev);
        BPLONG size = stat_uint_to_term((BPULONG)buf.st_size);
        ptr = heap_top;
        heap_top += STAT_SIZE;
        LOCAL_OVERFLOW_CHECK("file_stat");
        bp_stat = ADDTAG(ptr, STR);
        FOLLOW(ptr) = (BPLONG)BP_NEW_SYM("stat", STAT_SIZE-1);
        FOLLOW(ptr+1) = dev;
        FOLLOW(ptr+2) = ino;
        FOLLOW(ptr+3) = MAKEINT(buf.st_mode);
        FOLLOW(ptr+4) = MAKEINT(buf.st_nlink);
        FOLLOW(ptr+5) = MAKEINT(buf.st_uid);
        FOLLOW(ptr+6) = MAKEINT(buf.st_gid);
        FOLLOW(ptr+7) = rdev;
        FOLLOW(ptr+8) = size;
    }
    FOLLOW(ptr+9) = time_t_2_prolog(&buf.st_atime);
    FOLLOW(ptr+10) = time_t_2_prolog(&buf.st_mtime);
    FOLLOW(ptr+11) = time_t_2_prolog(&buf.st_ctime);
    return unify(ARG(2, 2), bp_stat);
}

int c_file_permission()
{
#ifdef WIN32
    struct stat buf;
#endif
    BPLONG op;
    int perm = 0;

    op = ARG(1, 2);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;


#ifdef WIN32
    if (stat(full_file_name, &buf) == -1L) {
        bp_exception = file_does_not_exist;
        return -1L;
    }

    if (buf.st_mode & _S_IREAD) {
        perm = (perm | 0x4);
    }
    if (buf.st_mode & _S_IWRITE) {
        perm = (perm | 0x2);
    }
    if (buf.st_mode & _S_IEXEC) {
        perm = (perm | 0x1);
    }
#else
    if (sys_access(full_file_name, F_OK) < 0) {
        if (!picatpath_read_fallback()) {
            bp_exception = file_does_not_exist;
            return -1L;
        }
    }
    if (sys_access(full_file_name, R_OK) == 0) {
        perm = (perm | 0x4);
    }
    if (sys_access(full_file_name, W_OK) == 0) {
        perm = (perm | 0x2);
    }
    if (sys_access(full_file_name, X_OK) == 0) {
        perm = (perm | 0x1);
    }
#endif
    return unify(ARG(2, 2), MAKEINT(perm));
}

int c_file_type() {
    struct stat buf;
    char *t;
    BPLONG op;

    op = ARG(1, 2);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;

    if (stat(full_file_name, &buf) == -1L) {
        bp_exception = file_does_not_exist;
        return -1L;
    }
    if (S_ISREG(buf.st_mode)) {
        t = "regular";
    } else if (S_ISDIR(buf.st_mode)) {
        t = "directory";
    } else if (S_ISFIFO(buf.st_mode)) {
        t = "fifo";
    } else if (S_ISLNK(buf.st_mode)) {
        t = "symbolic_link";
    } else if (S_ISSOCK(buf.st_mode)) {
        t = "socket";
    } else {
        t = "unknown";
    }
    return unify(ARG(2, 2), ADDTAG((BPLONG)BP_NEW_SYM(t, 0), ATM));
}

int c_directory_list() {
    BPLONG Name, List;

    Name = ARG(1, 2);
    List = ARG(2, 2);
    if (check_file_term(Name) != BP_TRUE) return BP_ERROR;
    if (get_file_name(Name) == NULL) return BP_ERROR;

#ifdef PICAT
    return c_directory_list_picat(List);
#else
    return c_directory_list_bp(List);
#endif
}

int c_directory_list_picat(BPLONG List) {
    struct stat buf;
    BPLONG lst;
    BPLONG_PTR lst_ptr;

    if (stat(full_file_name, &buf) == -1L) {
        bp_exception = file_does_not_exist;
        return BP_ERROR;
    }
    if (!S_ISDIR(buf.st_mode)) {
        return unify(List, nil_sym);
    }

#ifdef WIN32
    {WIN32_FIND_DATA found_file;
        HANDLE hFind = INVALID_HANDLE_VALUE;

        if (strlen(full_file_name)+2 >= sizeof(full_file_name)) {
            bp_exception = et_STRING_TOO_LONG;
            return BP_ERROR;
        }
        strcat(full_file_name, "\\*");
        if ((hFind = FindFirstFile(full_file_name, &found_file)) == INVALID_HANDLE_VALUE) {
            return unify(List, nil_sym);
        }
        lst = ADDTAG(heap_top, LST);
        while (1) {
            lst_ptr = heap_top;
            heap_top += 2;

            LOCAL_OVERFLOW_CHECK("file_list");
            FOLLOW(lst_ptr) = c_str_to_picat_str0(found_file.cFileName);
            if (FindNextFile(hFind, &found_file) == 0) {
                FOLLOW(lst_ptr+1) = nil_sym; break;
            }
            FOLLOW(lst_ptr+1) = ADDTAG(heap_top, LST);
        }
        FindClose( hFind );
        return unify(List, lst);
    }
#else
    {DIR *bp_dir;
        struct dirent *bp_dir_ptr;

        if ((bp_dir = opendir(full_file_name)) == NULL) {
            return unify(List, nil_sym);
        }
        bp_dir_ptr = readdir(bp_dir);
        if (bp_dir_ptr == NULL) return unify(List, nil_sym);
        lst = ADDTAG(heap_top, LST);
        while (1) {
            lst_ptr = heap_top;
            heap_top += 2;

            LOCAL_OVERFLOW_CHECK("file_list");

            FOLLOW(lst_ptr) = c_str_to_picat_str0(bp_dir_ptr->d_name);
            bp_dir_ptr = readdir(bp_dir);
            if (bp_dir_ptr == NULL) {
                FOLLOW(lst_ptr+1) = nil_sym; break;
            }
            FOLLOW(lst_ptr+1) = ADDTAG(heap_top, LST);
        }
        closedir(bp_dir);
        return unify(List, lst);
    }
#endif
}

int c_directory_list_bp(BPLONG List) {
    struct stat buf;
    BPLONG lst;
    BPLONG_PTR lst_ptr;

    if (stat(full_file_name, &buf) == -1L) {
        bp_exception = file_does_not_exist;
        return BP_ERROR;
    }
    if (!S_ISDIR(buf.st_mode)) {
        return unify(List, nil_sym);
    }

#ifdef WIN32
    {struct _finddata_t found_file;
        long hFind;

        if (strlen(full_file_name)+2 >= sizeof(full_file_name)) {
            bp_exception = et_STRING_TOO_LONG;
            return BP_ERROR;
        }
        strcat(full_file_name, "/*");
        if ((hFind = _findfirst(full_file_name, &found_file)) == -1L) {
            return unify(List, nil_sym);
        }

        lst = ADDTAG(heap_top, LST);
        while (1) {
            lst_ptr = heap_top;
            heap_top += 2;

            LOCAL_OVERFLOW_CHECK("file_list");

            FOLLOW(lst_ptr) = ADDTAG(BP_NEW_SYM(found_file.name, 0), ATM);
            if (_findnext( hFind, &found_file) != 0) {
                FOLLOW(lst_ptr+1) = nil_sym; break;
            }
            FOLLOW(lst_ptr+1) = ADDTAG(heap_top, LST);
        }
        _findclose( hFind );
        return unify(List, lst);
    }
#else
    {DIR *bp_dir;
        struct dirent *bp_dir_ptr;

        if ((bp_dir = opendir(full_file_name)) == NULL) {
            return unify(List, nil_sym);
        }
        bp_dir_ptr = readdir(bp_dir);
        if (bp_dir_ptr == NULL) return unify(List, nil_sym);
        lst = ADDTAG(heap_top, LST);
        while (1) {
            lst_ptr = heap_top;
            heap_top += 2;

            LOCAL_OVERFLOW_CHECK("file_list");

            FOLLOW(lst_ptr) = ADDTAG(BP_NEW_SYM(bp_dir_ptr->d_name, 0), ATM);
            bp_dir_ptr = readdir(bp_dir);
            if (bp_dir_ptr == NULL) {
                FOLLOW(lst_ptr+1) = nil_sym; break;
            }
            FOLLOW(lst_ptr+1) = ADDTAG(heap_top, LST);
        }
        closedir(bp_dir);
        return unify(List, lst);
    }
#endif
}

int c_mkdir()
{
    int res;
    BPLONG op;

    op = ARG(1, 1);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;

#ifdef WIN32
    res = _mkdir(full_file_name);
#else
    res = mkdir(full_file_name, 0777);
#endif
    if (res == 0) {
        return BP_TRUE;
    } else {
        bp_exception = permission_error;
        return BP_ERROR;
    }
}

int c_rmdir()
{
    int res;
    BPLONG op;

    op = ARG(1, 1);
    if (check_file_term(op) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op) == NULL) return BP_ERROR;


#ifdef WIN32
    res = _rmdir(full_file_name);
#else
    res = rmdir(full_file_name);
#endif
    if (res == 0) {
        return BP_TRUE;
    } else {
        bp_exception = permission_error;
        return BP_ERROR;
    }
}

int c_rename() {
    BPLONG res, op1, op2;
    char file_name1[MAX_STR_LEN], file_name2[MAX_STR_LEN];

    op1 = ARG(1, 2);
    if (check_file_term(op1) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op1) == NULL) return BP_ERROR;
    strcpy(file_name1, full_file_name);
    op2 = ARG(2, 2);
    if (check_file_term(op2) != BP_TRUE) return BP_ERROR;
    if (get_file_name(op2) == NULL) return BP_ERROR;
    strcpy(file_name2, full_file_name);

    //  printf("%s %s\n",file_name1,file_name2);

    res = rename(file_name1, file_name2);
    if (res == 0) {
        return BP_TRUE;
    }
    bp_exception = permission_error;
    return res;
}

int c_chdir() {
    BPLONG dir = ARG(1, 1);
    BPLONG_PTR top;

    DEREF(dir);
    if (check_file_term(dir) != BP_TRUE) return BP_ERROR;
    if (get_file_name(dir) == NULL) return BP_ERROR;
    if (chdir(full_file_name) != 0) return BP_FALSE;
    return BP_TRUE;
}

int c_get_cwd() {
    BPLONG dir = ARG(1, 1);
    BPLONG_PTR top;
    char f_name[MAX_STR_LEN];

    DEREF(dir);
    if (getcwd(f_name, MAX_STR_LEN-1) == NULL) return file_io_error();
    return unify(dir, ADDTAG(BP_NEW_SYM(f_name, 0), ATM));
}

int c_write_term() {
    BPLONG op;

    op = ARG(1, 1);
    return write_term(op);
}

void write_term1(BPLONG op, FILE *fp)
{
    FILE *tmp;
    tmp = curr_out;
    curr_out = fp;
    write_term(op);
    curr_out = tmp;
}

void write_list(BPLONG op)
{
    BPLONG_PTR top, list_ptr;

lab_start:
    list_ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
    op = FOLLOW(list_ptr);
    write_term(op);
    op = FOLLOW(list_ptr+1);
    DEREF(op);
    if (ISLIST(op)) {
        fprintf(curr_out, ",");
        goto lab_start;
    } else if (ISREF(op) || IsNumberedVar(op)) {
        fprintf(curr_out, "|");
        write_term(op);
        fprintf(curr_out, "]");
        fflush(curr_out);
    } else{
        fprintf(curr_out, "]");
        fflush(curr_out);
    }
}

int write_term(BPLONG op)
{
    SYM_REC_PTR sym_ptr;
    BPLONG op1;
    BPLONG_PTR dv_ptr;
    BPLONG i, arity;
    BPLONG_PTR top;

    SWITCH_OP(op, write_term_1,
              {fprintf(curr_out, "_" BPULONG_FMT_STR, op-(BPULONG)stack_low_addr);},

              {if (ISATOM(op)) {
                      sym_ptr = GET_ATM_SYM_REC(op);
                      bp_write_pname(GET_NAME(sym_ptr));
                  }
                  else fprintf(curr_out, BPLONG_FMT_STR, INTVAL(op));},

              {if (IsNumberedVar(op)) {fprintf(curr_out, "$V(" BPULONG_FMT_STR ")", INTVAL(op));} else { fprintf(curr_out, "["); write_list(op);}},

              {if (IS_FLOAT_PSC(op)) {
                      bp_write_double(op);
                  } else if (IS_BIGINT_PSC(op)) {
                      return bp_write_bigint(op);
                  } else if (cg_is_component(op)) {
                      cg_print_component(op);
                  } else {
                      sym_ptr = GET_STR_SYM_REC(op);
                      bp_write_pname(GET_NAME(sym_ptr));
                      if (GET_ARITY(sym_ptr) > 0) {
                          fprintf(curr_out, "(");
                          UNTAG_ADDR(op);
                          arity = GET_ARITY(sym_ptr);
                          for (i = 1; i <= arity; i++) {
                              op1 = *((BPLONG_PTR)op+i);
                              DEREF(op1);
                              write_term(op1);
                              if (i < arity) {
                                  fprintf(curr_out, ",");
                              }
                          }
                          fprintf(curr_out, ")");
                      }}},

              {dv_ptr = (BPLONG_PTR)UNTAGGED_TOPON_ADDR(op);
                  fprintf(curr_out, "_0" BPULONG_FMT_STR, (BPULONG)dv_ptr-(BPULONG)stack_low_addr);
                  if (!IS_UN_DOMAIN(dv_ptr))
                      print_domain(dv_ptr);});
    return check_output_error(curr_out);
}


int b_WRITE_IMAGE_c(BPLONG op)
{
    return write_image(op);
}

int write_image(BPLONG op)
{
    SYM_REC_PTR sym_ptr;
    BPLONG op1;
    BPLONG i, arity;
    BPLONG_PTR top;

    DEREF(op);
    switch (TAG(op)) {
    case REF :
        fprintf(curr_out, "var      " BPULONG_FMT_STR "\n", op);
        break;
    case LST :
        fprintf(curr_out, "list     " BPULONG_FMT_STR "\n", UNTAGGED_ADDR(op));
        UNTAG_ADDR(op);
        op1 = *(BPLONG_PTR)op;
        DEREF(op1);
        fprintf(curr_out, "car      " BPULONG_FMT_STR "\n", op1);
        op1 = *((BPLONG_PTR)op+1);
        DEREF(op1);
        fprintf(curr_out, "cdr      " BPULONG_FMT_STR "\n", op1);
        op1 = *(BPLONG_PTR)op;
        DEREF(op1);
        write_image(op1);
        op1 = *((BPLONG_PTR)op+1);
        DEREF(op1);
        write_image(op1);
        break;
    case ATM :
        if (ISATOM(op))
            fprintf(curr_out, "atom     " BPULONG_FMT_STR "\n", UNTAGGED_ADDR(op));
        else
            fprintf(curr_out, "int      " BPLONG_FMT_STR "\n", INTVAL(op));
        break;
    case STR:
        fprintf(curr_out, "str      " BPULONG_FMT_STR "\n", UNTAGGED_ADDR(op));
        sym_ptr = GET_STR_SYM_REC(op);
        UNTAG_ADDR(op);
        arity = GET_ARITY(sym_ptr);
        for (i = 1; i <= arity; i++) {
            op1 = *((BPLONG_PTR)op+i);
            DEREF(op1);
            fprintf(curr_out, BPLONG_FMT_STR "-arg    " BPULONG_FMT_STR "\n", i, op1);
        }
        for (i = 1; i <= arity; i++) {
            op1 = *((BPLONG_PTR)op+i);
            DEREF(op1);
            write_image(op1);
        }
        break;
    }
    return 1;
}


/**************** for ISO Prolog *********************/
int b_CURRENT_INPUT_f(BPLONG Index)
{

    ASSIGN_f_atom(Index, MAKEINT(in_file_i));
    return 1;
}

int b_CURRENT_OUTPUT_f(BPLONG Index)
{
    ASSIGN_f_atom(Index, MAKEINT(out_file_i));
    return 1;
}

int b_SET_BINARY_INPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_in_file_i;

    DEREF(Index);
    temp_in_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_in_file_i);

    if (file_table[temp_in_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_in_file_i].mode != READ_MODE) {
        bp_exception = c_permission_error(et_INPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_in_file_i].type != STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_INPUT, et_TEXT_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_input(temp_in_file_i);
}

int b_SET_TEXT_INPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_in_file_i;
    DEREF(Index);

    temp_in_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_in_file_i);
    if (file_table[temp_in_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_in_file_i].mode != READ_MODE && file_table[temp_in_file_i].mode != SOCKET) {
        bp_exception = c_permission_error(et_INPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_in_file_i].type != STREAM_TYPE_TEXT) {
        bp_exception = c_permission_error(et_INPUT, et_BINARY_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_input(temp_in_file_i);
}

int b_SET_INPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_in_file_i;
    DEREF(Index);
    temp_in_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_in_file_i);
    if (file_table[temp_in_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_in_file_i].mode != READ_MODE && file_table[temp_in_file_i].mode != SOCKET) {
        bp_exception = c_permission_error(et_INPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_input(temp_in_file_i);
}

int cc_set_input(BPLONG temp_in_file_i)
{
    file_table[in_file_i].lastc = lastc;
    file_table[in_file_i].line_no = curr_line_no;

    curr_in = file_table[temp_in_file_i].fdes;
    lastc = file_table[temp_in_file_i].lastc;
    curr_line_no = file_table[temp_in_file_i].line_no;
    in_file_i = temp_in_file_i;
    return 1;
}

int b_SET_BINARY_OUTPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_out_file_i;

    DEREF(Index);

    temp_out_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_out_file_i);
    if (file_table[temp_out_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_out_file_i].mode == READ_MODE) {
        bp_exception = c_permission_error(et_OUTPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_out_file_i].type != STREAM_TYPE_BINARY) {
        bp_exception = c_permission_error(et_OUTPUT, et_TEXT_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_output(temp_out_file_i);
}

int b_SET_TEXT_OUTPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_out_file_i;

    DEREF(Index);

    temp_out_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_out_file_i);
    if (file_table[temp_out_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_out_file_i].mode == READ_MODE) {
        bp_exception = c_permission_error(et_OUTPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_out_file_i].type != STREAM_TYPE_TEXT) {
        bp_exception = c_permission_error(et_OUTPUT, et_BINARY_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_output(temp_out_file_i);
}

int b_SET_OUTPUT_cc(BPLONG Index, BPLONG Source)
{
    BPLONG_PTR top;
    BPLONG temp_out_file_i;

    DEREF(Index);

    temp_out_file_i = INTVAL(Index);
    CHECK_FILE_INDEX(temp_out_file_i);
    if (file_table[temp_out_file_i].fdes == NULL) {
        bp_exception = c_existence_error(et_STREAM, Source);
        return BP_ERROR;
    }
    if (file_table[temp_out_file_i].mode == READ_MODE) {
        bp_exception = c_permission_error(et_OUTPUT, et_STREAM, Source);
        return BP_ERROR;
    }
    return cc_set_output(temp_out_file_i);
}

int cc_set_output(BPLONG temp_out_file_i)
{
    file_table[out_file_i].line_no = out_line_no;
    file_table[out_file_i].line_position = line_position;

    curr_out = file_table[temp_out_file_i].fdes;
    out_line_no = file_table[temp_out_file_i].line_no;
    line_position = file_table[temp_out_file_i].line_position;
    out_file_i = temp_out_file_i;
    return BP_TRUE;
}


int b_FLUSH_OUTPUT() {
    file_table[out_file_i].line_no = out_line_no;
    file_table[out_file_i].line_position = line_position;
    if (fflush(curr_out) == EOF) return file_io_error();
    return check_output_error(curr_out);
}

/********* functions called by asm.pl *********/
#ifdef M64BITS
int b_ASPN_i(BPLONG op1)
{
    int op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    op = (int)INTVAL(op1);
    op = MAKEINT32(op);
    EMIT4(op);
    return 1;
}

int c_ASPN_i()
{
    BPLONG op1;
    int op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    op1 = ARG(1, 1);
    DEREF(op1);
    op = (int)INTVAL(op1);
    op = MAKEINT32(op);
    EMIT4(op);
    return 1;
}
#else
int b_ASPN_i(BPLONG op1)
{
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    EMIT4(op1);
    return 1;
}

int c_ASPN_i()
{
    BPLONG op1;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    op1 = ARG(1, 1);
    DEREF(op1);
    EMIT4(op1);
    return 1;
}
#endif

int b_ASPN_c(BPLONG op1)
{
    BPLONG op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    op = INTVAL(op1);
    EMIT4(op);
    return 1;
}

int b_ASPN2_cc(BPLONG op1, BPLONG op2)
{
    BPLONG op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    op = INTVAL(op1);
    EMIT4(op);
    DEREF(op2);
    op = INTVAL(op2);
    EMIT4(op);
    return 1;
}

int b_ASPN3_ccc(BPLONG op1, BPLONG op2, BPLONG op3)
{
    BPLONG op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    op = INTVAL(op1);
    EMIT4(op);
    DEREF(op2);
    op = INTVAL(op2);
    EMIT4(op);
    DEREF(op3);
    op = INTVAL(op3);
    EMIT4(op);
    return 1;
}

int b_ASPN4_cccc(BPLONG op1, BPLONG op2, BPLONG op3, BPLONG op4)
{
    BPLONG op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    DEREF(op1);
    op = INTVAL(op1);
    EMIT4(op);
    DEREF(op2);
    op = INTVAL(op2);
    EMIT4(op);
    DEREF(op3);
    op = INTVAL(op3);
    EMIT4(op);
    DEREF(op4);
    op = INTVAL(op4);
    EMIT4(op);
    return 1;
}

int aspn() {
    BPLONG op;
    BYTE b1, b2, b3, b4;
    BPLONG_PTR top;

    op = ARG(1, 1);
    DEREF(op);
    op = INTVAL(op);
    EMIT4(op);
    return 1;
}

int b_GET_LINE_NO_cf(BPLONG Index, BPLONG no)
{
    BPLONG_PTR top;

    DEREF(Index); Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    file_table[in_file_i].line_no = curr_line_no;
    ASSIGN_f_atom(no, MAKEINT(file_table[Index].line_no));
    return 1;
}

int b_GET_LINE_POS_cf(BPLONG Index, BPLONG pos)
{
    BPLONG_PTR top;

    DEREF(Index); Index = INTVAL(Index);
    CHECK_FILE_INDEX(Index);
    file_table[out_file_i].line_position = line_position;
    ASSIGN_f_atom(pos, MAKEINT(file_table[Index].line_position));
    return 1;
}

static int check_format_result(int len) {
    if (len < 0) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    if ((size_t)len >= sizeof(bp_buf)) {
        bp_exception = et_STRING_TOO_LONG;
        return BP_ERROR;
    }
    return BP_TRUE;
}

static int output_formatted_buffer(int len) {
    if (check_format_result(len) == BP_ERROR) return BP_ERROR;
    if (format_output_dest == 0) {
        if (fwrite(bp_buf, 1, (size_t)len, curr_out) != (size_t)len) return file_io_error();
    } else {
        CHECK_CHARS_POOL_OVERFLOW(len);
        memcpy(chars_pool+chars_pool_index, bp_buf, len+1);
        chars_pool_index += len;
    }
    line_position += utf8_char_count(bp_buf, len);  /* columns, not bytes */
    return BP_TRUE;
}

int c_FORMAT_PRINT_INTEGER() {
    BPLONG control, arg, number;
    BPLONG_PTR top;
    char format[40];
    size_t len;
    int result;

    control = ARG(1, 3); DEREF(control); control = INTVAL(control);
    arg = ARG(2, 3); DEREF(arg);
    number = ARG(3, 3); DEREF(number); number = INTVAL(number);
    if (control <= 0 || control > UCHAR_MAX || strchr("diouxXc", (int)control) == NULL ||
        number <= -MAX_STR_LEN || number >= MAX_STR_LEN) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    arg = eval_arith(arg);
    if (arg == BP_ERROR) return BP_ERROR;
    if (ISINT(arg)) {
        arg = INTVAL(arg);
    } else if (ISFLOAT(arg)) {
        double val = floatval(arg);
        /* A cast outside BPLONG's range is undefined. */
        if (!(val >= (double)BP_MININT_1W && val <= (double)BP_MAXINT_1W)) {
            bp_exception = illegal_arguments;
            return BP_ERROR;
        }
        arg = (BPLONG)val;
    } else {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    if (control == 'c') {
        snprintf(format, sizeof(format), "%%%dc", (int)number);
        result = snprintf(bp_buf, sizeof(bp_buf), format, (int)arg);
    } else {
        snprintf(format, sizeof(format), "%%%d%s", (int)number, &BPLONG_FMT_STR[1]);
        len = strlen(format);
        format[len-1] = (char)control;
        if (control == 'd' || control == 'i')
            result = snprintf(bp_buf, sizeof(bp_buf), format, arg);
        else
            result = snprintf(bp_buf, sizeof(bp_buf), format, (BPULONG)arg);
    }
    return output_formatted_buffer(result);
}

int c_FORMAT_PRINT_FLOAT() {
    BPLONG control, arg, number;
    BPLONG_PTR top;
    double val;
    char format[40];

    control = ARG(1, 3); DEREF(control); control = INTVAL(control);
    arg = ARG(2, 3); DEREF(arg);
    number = ARG(3, 3); DEREF(number); number = INTVAL(number);
    if (control <= 0 || control > UCHAR_MAX || strchr("eEfFgGaA", (int)control) == NULL ||
        number < 0 || number >= MAX_STR_LEN) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    arg = eval_arith(arg);
    if (arg == BP_ERROR) return BP_ERROR;
    if (ISINT(arg)) {
        val = (double)INTVAL(arg);
    } else if (ISFLOAT(arg)) {
        val = floatval(arg);
    } else {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    snprintf(format, sizeof(format), "%%.%d%c", (int)number, (int)control);
    return output_formatted_buffer(snprintf(bp_buf, sizeof(bp_buf), format, val));
}

char *format_comma_separated_int(BPLONG amt) {
    char loc_buf[100];
    int i, j, c;

    sprintf(loc_buf, BPLONG_FMT_STR, amt);
    i = strlen(loc_buf)-1;
    j = MAX_STR_LEN-1;
    c = 0;
    bp_buf[j--] = '\0';
    while (i >= 0) {
        bp_buf[j--] = loc_buf[i--];
        c++;
        if (c%3 == 0) bp_buf[j--] = ',';
    }
    j++;
    if (bp_buf[j] == ',') j++;
    return (bp_buf+j);
}


int b_NAME0_cf(BPLONG op1, BPLONG op2)  /* op2 is made to be the string of the name of op1*/
{
    SYM_REC_PTR psc_ptr;
    CHAR_PTR name;
    register BPLONG_PTR top;

    DEREF(op1);
    /* [] is the EMPTY STRING and in BP it is also an ATOM (nil_sym,
       name "[]"); its codes are [], not the codes of the term
       representation "[ ]" */
    if (op1 == nil_sym) {
        return unify(op2, nil_sym);
    }
    if (ISATOM(op1)) {
        psc_ptr = GET_ATM_SYM_REC(op1);
        name = GET_NAME(psc_ptr);
        return string2codes(name, op2);
    } else if (ISINT(op1)) {
        sprintf(bp_buf, BPLONG_FMT_STR, INTVAL(op1));
        return string2codes(bp_buf, op2);
    } else if (IS_BIGINT(op1)) {
        int i = bp_write_bigint_to_str(op1, bp_buf, MAX_STR_LEN);
        if (i == BP_ERROR) {
            bp_exception = et_OUT_OF_MEMORY;
            return BP_ERROR;
        }
        return string2codes((bp_buf+i), op2);
    } else if (ISFLOAT(op1)) {
        bp_format_double(bp_buf, floatval(op1));
        return string2codes(bp_buf, op2);
    } else {
        bp_exception = illegal_arguments; return BP_ERROR;
    }
}  /* b_NAME0 */

/* a1 and a2 must be atoms */
int b_ATOM_CONCAT_ccf(BPLONG a1, BPLONG a2, BPLONG a3) {
    SYM_REC_PTR sym_ptr;
    CHAR_PTR char_ptr;
    int len;

    DEREF(a1);
    sym_ptr = GET_ATM_SYM_REC(a1);
    len = GET_LENGTH(sym_ptr);
    sprintf(bp_buf, "%s", GET_NAME(sym_ptr));
    char_ptr = bp_buf+len;
    DEREF(a2);
    sym_ptr = GET_ATM_SYM_REC(a2);
    len += GET_LENGTH(sym_ptr);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    if (len >= MAX_STR_LEN) {
        bp_exception = ADDTAG(str_RESOURCE_ERROR, ATM);
        return BP_ERROR;
    }
    ASSIGN_f_atom(a3, ADDTAG(insert_sym(bp_buf, len, 0), ATM));
    return BP_TRUE;
}

/*
  matm = "e$$glb$$" ++ atm
*/
int c_module_glb_pred_name() {
    BPLONG atm, matm;
    SYM_REC_PTR sym_ptr;
    CHAR_PTR char_ptr;
    int len;
  
    atm = ARG(1, 2);
    matm = ARG(2, 2);
  
    bp_buf[0] = 'e';  bp_buf[1] = '$'; bp_buf[2] = '$';
    bp_buf[3] = 'g';  bp_buf[4] = 'l'; bp_buf[5] = 'b';
    bp_buf[6] = '$';  bp_buf[7] = '$'; 
  
    char_ptr = bp_buf+8;

    DEREF(atm);
    sym_ptr = GET_ATM_SYM_REC(atm);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;
    *char_ptr = '\0';
    len = char_ptr - bp_buf;

    unify(matm, ADDTAG(insert_sym(bp_buf, len, 0), ATM));
    return BP_TRUE;
}

/*
  matm = "e$$glb$$f$$" ++ atm
*/
int c_module_glb_func_name() {
    BPLONG atm, matm;
    SYM_REC_PTR sym_ptr;
    CHAR_PTR char_ptr;
    int len;

    atm = ARG(1, 2);
    matm = ARG(2, 2);
  
    bp_buf[0] = 'e';  bp_buf[1] = '$'; bp_buf[2] = '$';
    bp_buf[3] = 'g';  bp_buf[4] = 'l'; bp_buf[5] = 'b';
    bp_buf[6] = '$';  bp_buf[7] = '$';
    bp_buf[8] = 'f';  bp_buf[9] = '$';  bp_buf[10] = '$';   
  
    char_ptr = bp_buf+11;

    DEREF(atm);
    sym_ptr = GET_ATM_SYM_REC(atm);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;
    *char_ptr = '\0';
    len = char_ptr - bp_buf;

    unify(matm, ADDTAG(insert_sym(bp_buf, len, 0), ATM));
    return BP_TRUE;
}

/*
  matm = "e$$" ++ m ++ "$$" ++ atm
*/
int c_module_qualified_pred_name() {
    BPLONG m, atm, matm;
    SYM_REC_PTR sym_ptr;
    CHAR_PTR char_ptr;
    int len;

    m = ARG(1, 3);
    atm = ARG(2, 3);
    matm = ARG(3, 3);
    bp_buf[0] = 'e';  bp_buf[1] = '$'; bp_buf[2] = '$';
    char_ptr = bp_buf+3;

    DEREF(m);
    sym_ptr = GET_ATM_SYM_REC(m);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;

    char_ptr[0] = '$';
    char_ptr[1] = '$';
    char_ptr += 2;

    DEREF(atm);
    sym_ptr = GET_ATM_SYM_REC(atm);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;
    *char_ptr = '\0';
    len = char_ptr - bp_buf;

    unify(matm, ADDTAG(insert_sym(bp_buf, len, 0), ATM));
    return BP_TRUE;
}

/*
  matm = "e$$" ++ m ++ "$$f$$" ++ atm
*/
int c_module_qualified_func_name() {
    BPLONG m, atm, matm;
    SYM_REC_PTR sym_ptr;
    CHAR_PTR char_ptr;
    int len;

    m = ARG(1, 3);
    atm = ARG(2, 3);
    matm = ARG(3, 3);
    bp_buf[0] = 'e';  bp_buf[1] = '$'; bp_buf[2] = '$';
    char_ptr = bp_buf+3;

    DEREF(m);
    sym_ptr = GET_ATM_SYM_REC(m);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;

    char_ptr[0] = '$';  char_ptr[1] = '$';
    char_ptr[2] = 'f';  char_ptr[3] = '$';  char_ptr[4] = '$';  
    char_ptr += 5;

    DEREF(atm);
    sym_ptr = GET_ATM_SYM_REC(atm);
    sprintf(char_ptr, "%s", GET_NAME(sym_ptr));
    len = GET_LENGTH(sym_ptr);
    char_ptr += len;
    *char_ptr = '\0';
    len = char_ptr - bp_buf;

    unify(matm, ADDTAG(insert_sym(bp_buf, len, 0), ATM));
    return BP_TRUE;
}

/* for Picat */
int print_term_to_buf(BPLONG term) {
    DEREF(term);
    if (ISREF(term)) {
        sprintf(bp_buf, "_" BPULONG_FMT_STR, (BPULONG)term-(BPULONG)stack_low_addr);
    } else if (ISINT(term)) {
        sprintf(bp_buf, BPLONG_FMT_STR, INTVAL(term));
    } else if (ISATOM(term)) {
        SYM_REC_PTR sym_ptr;
        sym_ptr = (SYM_REC_PTR)GET_ATM_SYM_REC(term);
        sprintf(bp_buf, "%s", GET_NAME(sym_ptr));
    } else if (TAG(term) == STR) {
        if (IS_SUSP_VAR(term)) {
            sprintf(bp_buf, "_0" BPULONG_FMT_STR, (BPULONG)UNTAGGED_TOPON_ADDR(term)-(BPULONG)stack_low_addr);
        } else if (ISFLOAT(term)) {
            bp_format_double(bp_buf, floatval(term));
        } else if (IS_BIGINT(term)) {
            int j, i = bp_write_bigint_to_str(term, bp_buf, MAX_STR_LEN);  /* stored in bp_buf from index i to MAX_STR_LEN-1 */
            if (i == BP_ERROR) return BP_ERROR;
            j = 0;
            while (i != MAX_STR_LEN) {  /* copy to the beginning of bp_buf */
                bp_buf[j] = bp_buf[i];
                i++; j++;
            }
        } else {
            return BP_FALSE;
        }
    } else {
        return BP_FALSE;
    }

    return BP_TRUE;
}

BPLONG c_str_to_picat_str0(CHAR_PTR str) {
    c_str_to_picat_str(str, (BPLONG)(local_top-1), (BPLONG)local_top);
    FOLLOW(FOLLOW(local_top)) = nil_sym;
    return FOLLOW(local_top-1);
}

void c_str_to_picat_str(CHAR_PTR str, BPLONG lst, BPLONG lstr) {
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;
    CHAR_PTR ch_ptr;

    ret_lst_ptr = &ret_lst;
    ch_ptr = str;

    if ((*ch_ptr) == '\0') {
        FOLLOW(heap_top) = (BPLONG)heap_top;
        ASSIGN_v_heap_term(lst, (BPLONG)heap_top);
        ASSIGN_v_heap_term(lstr, (BPLONG)heap_top);
        heap_top++;
        return;
    }
    while ((*ch_ptr) != '\0') {
        CHAR_PTR ch_ptr0 = ch_ptr;
        utf8_char_to_codepoint(&ch_ptr);
        FOLLOW(heap_top) = ADDTAG(insert_sym(ch_ptr0, (ch_ptr-ch_ptr0), 0), ATM);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top;
        heap_top++;
        LOCAL_OVERFLOW_CHECK("to_string");
    }
    FOLLOW(ret_lst_ptr) = (BPLONG)ret_lst_ptr;
    ASSIGN_v_heap_term(lst, ret_lst);
    ASSIGN_v_heap_term(lstr, (BPLONG)ret_lst_ptr);
}

/* change a Picat or Prolog string (atom or lst) to a C string (buf) */
int pp_str_to_c_str(BPLONG lst, char *buf, BPLONG buf_size) {
    BPLONG used = 0;
    SYM_REC_PTR atom;

    if (buf_size <= 0) {
        bp_exception = et_STRING_TOO_LONG;
        return BP_ERROR;
    }
    buf[0] = '\0';
    DEREF(lst);
    /* [] is the EMPTY STRING and in BP it is also an ATOM (nil_sym, name
       "[]"); it must be handled before the atom case or every formatter
       turns the empty string into its term representation "[]" */
    if (lst == nil_sym) {
        return BP_TRUE;
    }
    if (ISATOM(lst)) {
        atom = GET_ATM_SYM_REC(lst);
        used = GET_LENGTH(atom);
        if (used >= buf_size) goto too_long;
        memcpy(buf, GET_NAME(atom), used);
        buf[used] = '\0';
        return BP_TRUE;
    }
    while (ISLIST(lst)) {
        BPLONG_PTR ptr = (BPLONG_PTR)UNTAGGED_ADDR(lst);
        BPLONG car = FOLLOW(ptr);
        BPLONG len;
        DEREF(car);
        if (ISATOM(car)) {
            atom = GET_ATM_SYM_REC(car);
            len = GET_LENGTH(atom);
            if (len >= buf_size-used) goto too_long;
            memcpy(buf+used, GET_NAME(atom), len);
            used += len;
        } else if (ISINT(car)) {
            if (used >= buf_size-1) goto too_long;
            buf[used++] = (char)INTVAL(car);
        } else {
            bp_exception = illegal_arguments;
            return BP_ERROR;
        }
        buf[used] = '\0';
        lst = FOLLOW(ptr+1);
        DEREF(lst);
    }
    if (lst != nil_sym) {
        bp_exception = illegal_arguments;
        return BP_ERROR;
    }
    return BP_TRUE;

too_long:
    bp_exception = et_STRING_TOO_LONG;
    return BP_ERROR;
}

/* term must be one of the following: variable, atom, integer, and real */
int b_TO_STRING_cff(BPLONG term, BPLONG lst, BPLONG lstr) {
    if (print_term_to_buf(term) == BP_FALSE) return BP_FALSE;
    c_str_to_picat_str(bp_buf, lst, lstr);
    return BP_TRUE;
}

int b_TO_QUOTED_STRING_cff(BPLONG term, BPLONG lst, BPLONG lstr) {
    SYM_REC_PTR sym_ptr;

    DEREF(term);
    if (!ISATOM(term)) {
        return b_TO_STRING_cff(term, lst, lstr);
    }
    sym_ptr = GET_ATM_SYM_REC(term);
    if (bp_write_qname_to_bp_buf(GET_NAME(sym_ptr), GET_LENGTH(sym_ptr)) == BP_ERROR) return BP_ERROR;
    c_str_to_picat_str(bp_buf, lst, lstr);
    return BP_TRUE;
}

int b_TO_CODES_cff(BPLONG term, BPLONG lst, BPLONG lstr) {
    BPLONG ret_lst, code;
    BPLONG_PTR ret_lst_ptr;
    char *ch_ptr;
    if (print_term_to_buf(term) == BP_ERROR) return BP_ERROR;

    ret_lst_ptr = &ret_lst;
    ch_ptr = bp_buf;

    while (*ch_ptr != '\0') {
        code = utf8_char_to_codepoint(&ch_ptr);
        FOLLOW(heap_top) = MAKEINT(code);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top;
        heap_top++;
        LOCAL_OVERFLOW_CHECK("to_string");
    }
    if (ret_lst_ptr == &ret_lst) {  /* for the atom '' */
        return unify(lst, lstr);  /* nothing is added to the difference list */
    } else {
        FOLLOW(ret_lst_ptr) = (BPLONG)ret_lst_ptr;
        ASSIGN_v_heap_term(lst, ret_lst);
        ASSIGN_v_heap_term(lstr, (BPLONG)ret_lst_ptr);
        return BP_TRUE;
    }
}

/* print a primitive into FD, fails if term is not primitive */
int b_PICAT_PRINT_PRIMITIVE_cc(BPLONG FDIndex, BPLONG term) {
    BPLONG saved_out_file_i = out_file_i;
    int res;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (FDIndex == out_file_i) return b_WRITE_QUICK_c(term);
    /* Switch with cc_set_output so each stream keeps its own column, and
       switch back afterwards: printing to FD must not make FD the current
       output for later write/format calls. */
    cc_set_output(FDIndex);
    res = b_WRITE_QUICK_c(term);
    cc_set_output(saved_out_file_i);
    return res;
}

/* write a primitive into FD, fails if term is not primitive */
int b_PICAT_WRITE_PRIMITIVE_cc(BPLONG FDIndex, BPLONG term) {
    BPLONG saved_out_file_i = out_file_i;
    int res;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (FDIndex == out_file_i) return b_WRITEQ_QUICK_c(term);
    cc_set_output(FDIndex);  /* see b_PICAT_PRINT_PRIMITIVE_cc */
    res = b_WRITEQ_QUICK_c(term);
    cc_set_output(saved_out_file_i);
    return res;
}

/* This primitive receives one conversion and one value from the formatter.
 * Reject extra arguments, dynamic widths, %n, and incompatible C types, and
 * normalize integer lengths to the actual width of BPLONG. */
static int normalize_value_format(const char *input, char *output, char *conversion) {
    const char *p = input;
    size_t used = 0;
    int count = 0;
    *conversion = '\0';
    while (*p != '\0') {
        const char *start, *length_start;
        char c;
        size_t n;
        int width;
        if (*p != '%') {
            if (used+1 >= MAX_STR_LEN) goto too_long;
            output[used++] = *p++;
            continue;
        }
        start = p++;
        if (*p == '%') {
            if (used+2 >= MAX_STR_LEN) goto too_long;
            output[used++] = '%'; output[used++] = *p++;
            continue;
        }
        if (++count > 1) goto invalid;
        while (*p != '\0' && strchr("-+ #0", *p) != NULL) p++;
        width = 0;
        while (*p >= '0' && *p <= '9') {
            width = width*10 + (*p++-'0');
            if (width >= MAX_STR_LEN) goto too_long;
        }
        if (*p == '.') {
            p++;
            width = 0;
            while (*p >= '0' && *p <= '9') {
                width = width*10 + (*p++-'0');
                if (width >= MAX_STR_LEN) goto too_long;
            }
        }
        length_start = p;
        if (*p == 'l') {
            p++;
            if (*p == 'l') p++;
        }
        c = *p;
        if (c == '\0' || strchr("diouxXceEfFgGaAs", c) == NULL) goto invalid;
        /* Wide characters/strings and long double are not supplied here. */
        if (p != length_start && (c == 's' || c == 'c' ||
            (strchr("eEfFgGaA", c) != NULL && p-length_start != 1))) goto invalid;
        n = (size_t)(length_start-start);
        if (used+n+strlen(BPLONG_FMT_STR)+1 >= MAX_STR_LEN) goto too_long;
        memcpy(output+used, start, n);
        used += n;
        if (strchr("diouxX", c) != NULL) {
            n = strlen(BPLONG_FMT_STR)-2;  /* skip '%' and the final 'd' */
            memcpy(output+used, &BPLONG_FMT_STR[1], n);
            used += n;
        }
        output[used++] = c;
        *conversion = c;
        p++;
    }
    output[used] = '\0';
    return BP_TRUE;
invalid:
    bp_exception = illegal_arguments;
    return BP_ERROR;
too_long:
    bp_exception = et_STRING_TOO_LONG;
    return BP_ERROR;
}

int c_PICAT_FORMAT_TO_STRING_ccff() {
    BPLONG Format, Val, Str, StrR;
    char format_str[MAX_STR_LEN], safe_format[MAX_STR_LEN], str[MAX_STR_LEN];
    char conversion;
    int len;

    Format = ARG(1, 4); DEREF(Format);
    Val = ARG(2, 4); DEREF(Val);
    Str = ARG(3, 4); DEREF(Str);
    StrR = ARG(4, 4); DEREF(StrR);
    if (pp_str_to_c_str(Format, format_str, sizeof(format_str)) == BP_ERROR) return BP_ERROR;
    if (normalize_value_format(format_str, safe_format, &conversion) == BP_ERROR) return BP_ERROR;
    if (conversion == '\0') {
        len = snprintf(bp_buf, sizeof(bp_buf), safe_format, 0);
    } else if (strchr("diouxXc", conversion) != NULL) {
        BPLONG value;
        if (ISINT(Val)) value = INTVAL(Val);
        else if (IS_BIGINT(Val)) value = bp_bigint_to_int(Val);
        else goto invalid;
        if (conversion == 'c')
            len = snprintf(bp_buf, sizeof(bp_buf), safe_format, (int)value);
        else if (conversion == 'd' || conversion == 'i')
            len = snprintf(bp_buf, sizeof(bp_buf), safe_format, value);
        else
            len = snprintf(bp_buf, sizeof(bp_buf), safe_format, (BPULONG)value);
    } else if (strchr("eEfFgGaA", conversion) != NULL) {
        double value;
        if (ISFLOAT(Val)) value = floatval(Val);
        else if (ISINT(Val)) value = (double)INTVAL(Val);
        else goto invalid;
        len = snprintf(bp_buf, sizeof(bp_buf), safe_format, value);
    } else {
        if (pp_str_to_c_str(Val, str, sizeof(str)) == BP_ERROR) return BP_ERROR;
        len = snprintf(bp_buf, sizeof(bp_buf), safe_format, str);
    }
    if (check_format_result(len) == BP_ERROR) return BP_ERROR;
    c_str_to_picat_str(bp_buf, Str, StrR);
    return BP_TRUE;
invalid:
    bp_exception = illegal_arguments;
    return BP_ERROR;
}

int c_PICAT_GETENV_cf() {
    BPLONG EnvVarName, EnvValStr;
    CHAR_PTR env_val;
    char env_name[MAX_STR_LEN];

    EnvVarName = ARG(1, 2); DEREF(EnvVarName);
    EnvValStr = ARG(2, 2);
    if (!ISATOM(EnvVarName) && !b_IS_STRING_c(EnvVarName)) {
        bp_exception = illegal_arguments; return BP_ERROR;
    }
    /* Not get_file_name(): a variable name must not be tilde-expanded or
       have a trailing '/' removed. */
    if (pp_str_to_c_str(EnvVarName, env_name, sizeof(env_name)) == BP_ERROR) return BP_ERROR;
    env_val = getenv(env_name);
    if (env_val == NULL) {
        return BP_FALSE;
    }
    FOLLOW(local_top) = (BPLONG)local_top;  /* borrow this cell to store the tail */
    c_str_to_picat_str(env_val, EnvValStr, (BPLONG)local_top);
    FOLLOW(FOLLOW(local_top)) = nil_sym;
    return BP_TRUE;
}

int c_PICAT_GET_CWD_f() {
    BPLONG dir = ARG(1, 1);
    BPLONG_PTR top;
    char f_name[MAX_STR_LEN];

    DEREF(dir);
    if (getcwd(f_name, MAX_STR_LEN-1) == NULL) return file_io_error();

    FOLLOW(local_top) = (BPLONG)local_top;  /* borrow this cell to store the tail */
    c_str_to_picat_str(f_name, dir, (BPLONG)local_top);
    FOLLOW(FOLLOW(local_top)) = nil_sym;
    return BP_TRUE;
}

int b_GET_NEXT_PICAT_TOKEN_cff(BPLONG FDIndex, BPLONG TokenType, BPLONG TokenVal) {
    /* Saved state of the current input; lastc is a BPLONG and must not be
       narrowed to a char.  Initialised here so every build restores it. */
    FILE *in_fptr = curr_in;
    BPLONG tmp_lastc = lastc;
    BPLONG tmp_line_no = curr_line_no;
    int res;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
#ifndef BPSOLVER
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
#endif
    if (FDIndex != in_file_i) {
        curr_in = file_table[FDIndex].fdes;
        lastc = file_table[FDIndex].lastc;
        curr_line_no = file_table[FDIndex].line_no;
    }

    res = b_NEXT_TOKEN_ff(TokenType, TokenVal);

    if (FDIndex != in_file_i) {
        file_table[FDIndex].lastc = lastc;
        file_table[FDIndex].line_no = curr_line_no;

        curr_in = in_fptr;
        lastc = tmp_lastc;
        curr_line_no = tmp_line_no;
    }
    return (res == BP_ERROR ? BP_ERROR : BP_TRUE);
}

/***********************************************/
/* read one byte */
int b_READ_BYTE_cf(BPLONG FDIndex, BPLONG Byt) {
    FILE *in_fptr;
    BPLONG b;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    file_table[FDIndex].lastc = ' ';

    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
    }
    ASSIGN_f_atom(Byt, MAKEINT(b));

    return BP_TRUE;
}


int b_PEEK_BYTE_cf(BPLONG FDIndex, BPLONG Byt) {
    FILE *in_fptr;
    BPLONG b;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
    } else {
        ungetc(b, in_fptr);
    }
    ASSIGN_f_atom(Byt, MAKEINT(b));
    return BP_TRUE;
}

/* read up to N (>0) bytes */
int b_READ_BYTE_ccf(BPLONG FDIndex, BPLONG N, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    file_table[FDIndex].lastc = ' ';
    in_fptr = file_table[FDIndex].fdes;

    DEREF(N); N = INTVAL(N);
    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF && N > 0) {
        FOLLOW(heap_top) = MAKEINT(b);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        LOCAL_OVERFLOW_CHECK("read_byte");
        b = getc(in_fptr);
        N--;
    }
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
    } else {
        ungetc((unsigned char)b, in_fptr);
    }
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/***********************************************/
int b_READ_CHAR_cf(BPLONG FDIndex, BPLONG Ch) {
    FILE *in_fptr;
    BPLONG b;


    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    file_table[FDIndex].lastc = ' ';

    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
        b = eof_atom;
    } else {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            *ch_ptr = '\0';
            b = ADDTAG(insert_sym(s, (ch_ptr-s), 0), ATM);
        } else {
            b = char_sym_table[(char)b];
        }
    }
    ASSIGN_f_atom(Ch, b);
    return BP_TRUE;
}

int b_PEEK_CHAR_cf(BPLONG FDIndex, BPLONG Ch) {
    FILE *in_fptr;
    BPLONG b;
    long pos;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;

    pos = ftell(in_fptr);
    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
        b = eof_atom;
    } else {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            *ch_ptr = '\0';
            b = ADDTAG(insert_sym(s, (ch_ptr-s), 0), ATM);
            peek_restore(in_fptr, pos, s, (int)(ch_ptr - s));
        } else {
            ungetc((unsigned char)b, in_fptr);
            b = char_sym_table[(char)b];
        }
    }
    ASSIGN_f_atom(Ch, b);
    return BP_TRUE;
}

/* read up to N (>0) chars */
int b_READ_CHAR_ccf(BPLONG FDIndex, BPLONG N, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    file_table[FDIndex].lastc = ' ';
    in_fptr = file_table[FDIndex].fdes;
    DEREF(N); N = INTVAL(N);
    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF && N > 0) {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            *ch_ptr = '\0';
            b = ADDTAG(insert_sym(s, (ch_ptr-s), 0), ATM);
        } else {
            b = char_sym_table[(char)b];
        }
        FOLLOW(heap_top) = b;
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        LOCAL_OVERFLOW_CHECK("read_char");
        b = getc(in_fptr);
        N--;
    }
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
    } else {
        ungetc((unsigned char)b, in_fptr);
    }
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/***********************************************/
int b_READ_CHAR_CODE_cf(BPLONG FDIndex, BPLONG Ch) {
    FILE *in_fptr;
    BPLONG b;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);

    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    file_table[FDIndex].lastc = ' ';
    in_fptr = file_table[FDIndex].fdes;

    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
        b = -1;
    } else {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            b = utf8_getc(in_fptr, b);
        }
    }
    ASSIGN_f_atom(Ch, MAKEINT(b));
    return BP_TRUE;
}

int b_PEEK_CHAR_CODE_cf(BPLONG FDIndex, BPLONG Ch) {
    FILE *in_fptr;
    BPLONG b;
    long pos;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;

    pos = ftell(in_fptr);
    b = getc(in_fptr);
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
        b = -1;
    } else {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            peek_restore(in_fptr, pos, s, (int)(ch_ptr - s));
        } else {
            ungetc((unsigned char)b, in_fptr);
        }
    }
    ASSIGN_f_atom(Ch, MAKEINT(b));
    return BP_TRUE;
}

/* read up to N (>0) chars */
int b_READ_CHAR_CODE_ccf(BPLONG FDIndex, BPLONG N, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    file_table[FDIndex].lastc = ' ';
    in_fptr = file_table[FDIndex].fdes;
    DEREF(N); N = INTVAL(N);
    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF && N > 0) {
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            b = utf8_getc(in_fptr, b);
        }
        FOLLOW(heap_top) = MAKEINT(b);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        LOCAL_OVERFLOW_CHECK("read_char_code");
        b = getc(in_fptr);
        N--;
    }
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
    } else {
        ungetc((unsigned char)b, in_fptr);
    }
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/***********************************************/
int b_READ_FILE_BYTES_cf(BPLONG FDIndex, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != READ_MODE) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    file_table[FDIndex].lastc = ' ';

    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF) {
        LOCAL_OVERFLOW_CHECK_WITH_MARGIN("read_file", 1000);
        FOLLOW(heap_top) = MAKEINT(b);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        b = getc(in_fptr);
    }
    if (ferror(in_fptr)) return file_io_error();
    clearerr(in_fptr);
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/* read all the chars in a file into a list */
int b_READ_FILE_CHARS_cf(BPLONG FDIndex, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != READ_MODE) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;
    file_table[FDIndex].lastc = ' ';

    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF) {
        LOCAL_OVERFLOW_CHECK_WITH_MARGIN("read_file", 1000);
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            *ch_ptr = '\0';
            b = ADDTAG(insert_sym(s, (ch_ptr-s), 0), ATM);
        } else {
            b = char_sym_table[(char)b];
        }
        FOLLOW(heap_top) = b;
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        b = getc(in_fptr);
    }
    if (ferror(in_fptr)) return file_io_error();
    clearerr(in_fptr);
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/* read all the char codes in a file into a list */
int b_READ_FILE_CODES_cf(BPLONG FDIndex, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    file_table[FDIndex].lastc = ' ';
    if (file_table[FDIndex].mode != READ_MODE) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    in_fptr = file_table[FDIndex].fdes;

    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF) {
        LOCAL_OVERFLOW_CHECK_WITH_MARGIN("read_file", 1000);
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            b = utf8_getc(in_fptr, b);
        }
        FOLLOW(heap_top) = MAKEINT(b);
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        ret_lst_ptr = heap_top++;
        b = getc(in_fptr);
    }
    if (ferror(in_fptr)) return file_io_error();
    clearerr(in_fptr);
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/* read the next line into a list */
int b_READ_LINE_cf(BPLONG FDIndex, BPLONG Lst) {
    FILE *in_fptr;
    BPLONG b;
    BPLONG ret_lst;
    BPLONG_PTR ret_lst_ptr;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    if (file_table[FDIndex].mode != 0) {
        bp_exception = input_stream_expected;
        return BP_ERROR;
    }
    file_table[FDIndex].lastc = ' ';
    in_fptr = file_table[FDIndex].fdes;

    b = getc(in_fptr);
    ret_lst_ptr = &ret_lst;
    while (b != EOF && b != '\n') {
        if (b == '\r') {
            int next = getc(in_fptr);
            if (next == '\n' || next == EOF) {  /* CR LF, or CR at the end */
                b = next;
                continue;
            }
            ungetc(next, in_fptr);  /* a lone CR is part of the line */
        }
        if (b & 0x80) {  /* leading byte of a utf8 char? */
            char s[5], *ch_ptr;
            b = utf8_getc(in_fptr, b);
            ch_ptr = utf8_codepoint_to_str(b, s);
            *ch_ptr = '\0';
            b = ADDTAG(insert_sym(s, (ch_ptr-s), 0), ATM);
        } else {
            b = char_sym_table[(char)b];
        }
        FOLLOW(heap_top) = b;
        FOLLOW(ret_lst_ptr) = ADDTAG(heap_top, LST);
        heap_top++;
        LOCAL_OVERFLOW_CHECK_WITH_MARGIN("read_line", 1000);
        ret_lst_ptr = heap_top++;
        b = getc(in_fptr);
    }
    if (b == EOF) {
        if (ferror(in_fptr)) return file_io_error();
        clearerr(in_fptr);
        if (ret_lst_ptr == &ret_lst) {
            ASSIGN_f_atom(Lst, eof_atom);
            return BP_TRUE;
        }
    }
    FOLLOW(ret_lst_ptr) = nil_sym;
    ASSIGN_v_heap_term(Lst, ret_lst);

    return BP_TRUE;
}

/* write one byte or a list of bytes into FD */
int b_WRITE_BYTE_cc(BPLONG FDIndex, BPLONG op) {
    FILE *out_fptr;
    BPLONG op0;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    out_fptr = file_table[FDIndex].fdes;
    if (file_table[FDIndex].mode == 0) {
        bp_exception = output_stream_expected;
        return BP_ERROR;
    }
    DEREF(op);
    op0 = op;
    if (ISINT(op)) {
        op = INTVAL(op);
        if (op < 0 || op > 255) {
            bp_exception = c_type_error(et_BYTE, op0);
            return BP_ERROR;
        }
        if (putc(op, out_fptr) == EOF) return file_io_error();
        return BP_TRUE;
    } else if (ISLIST(op)) {
        BPLONG byt;
        BPLONG_PTR lst_ptr;

        do {
            lst_ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
            byt = FOLLOW(lst_ptr); DEREF(byt);
            if (ISINT(byt)) {
                byt = INTVAL(byt);
                if (byt < 0 || byt > 255) {
                    bp_exception = c_type_error(et_BYTE, op0);
                    return BP_ERROR;
                }
                if (putc(byt, out_fptr) == EOF) return file_io_error();
            } else {
                bp_exception = c_type_error(et_INTEGER, op0);
                return BP_ERROR;
            }
            op = FOLLOW(lst_ptr+1); DEREF(op);
        } while (ISLIST(op));
        if (op == nil_sym) {
            return BP_TRUE;
        } else {
            bp_exception = c_type_error(et_LIST, op0);
            return BP_ERROR;
        }
    } else {
        if (ISREF(op)) {
            bp_exception = et_INSTANTIATION_ERROR;
            return BP_ERROR;
        }
        bp_exception = c_type_error(et_BYTE, op);
        return BP_ERROR;
    }
}


/* op is known to be an atom */
int b_put_char(FILE *out_fptr, BPLONG op) {
    SYM_REC_PTR sym_ptr;
    BPLONG len;
    char *ch_ptr;
    sym_ptr = (SYM_REC_PTR)GET_ATM_SYM_REC(op);
    len = GET_LENGTH(sym_ptr);
    ch_ptr = GET_NAME(sym_ptr);
    if (len == 1) {
        if (putc((unsigned char)*ch_ptr, out_fptr) == EOF) return file_io_error();
    } else if ((len <= 4) && (utf8_nchars(ch_ptr) == 1)) {
        int c;
        c = *ch_ptr++;
        while (c != '\0') {
            if (putc((unsigned char)c, out_fptr) == EOF) return file_io_error();
            c = *ch_ptr++;
        }
    } else {
        bp_exception = char_expected;
        return BP_ERROR;
    }
    return BP_TRUE;
}

/* write one char or a list of chars into FD */
int b_WRITE_CHAR_cc(BPLONG FDIndex, BPLONG op) {
    FILE *out_fptr;
    BPLONG op0;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    out_fptr = file_table[FDIndex].fdes;
    if (file_table[FDIndex].mode == 0) {
        bp_exception = output_stream_expected;
        return BP_ERROR;
    }
    DEREF(op);
    op0 = op;
    if (ISATOM(op)) {
        if (b_put_char(out_fptr, op) == BP_ERROR) {
            return BP_ERROR;
        }
        return BP_TRUE;
    } else if (ISLIST(op)) {
        BPLONG atm;
        BPLONG_PTR lst_ptr;

        do {
            lst_ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
            atm = FOLLOW(lst_ptr); DEREF(atm);
            if (ISATOM(atm)) {
                if (b_put_char(out_fptr, atm) == BP_ERROR) {
                    return BP_ERROR;
                }
            } else {
                bp_exception = c_type_error(atom_expected, atm);
                return BP_ERROR;
            }
            op = FOLLOW(lst_ptr+1); DEREF(op);
        } while (ISLIST(op));
        if (op == nil_sym) {
            return BP_TRUE;
        } else {
            bp_exception = c_type_error(et_LIST, op0);
            return BP_ERROR;
        }
    } else {
        if (ISREF(op)) {
            bp_exception = et_INSTANTIATION_ERROR;
            return BP_ERROR;
        }
        bp_exception = c_type_error(et_CHARACTER, op);
        return BP_ERROR;
    }
}

/* op is known to be an integer */
int b_put_char_code(FILE *out_fptr, BPLONG op) {
    if (op < 0 || op > 0x10ffff) {  /* not a character code */
        bp_exception = c_representation_error(et_CHARACTER_CODE);
        return BP_ERROR;
    }
    if (op <= 127) {
        if (putc(op, out_fptr) == EOF) return file_io_error();
    } else {  /* unicode, write in utf8 format */
        char s[5], *ch_ptr, *ch_ptr0;
        ch_ptr = utf8_codepoint_to_str(op, s);
        ch_ptr0 = s;
        while (ch_ptr0 < ch_ptr) {
            if (putc((unsigned char)*ch_ptr0++, out_fptr) == EOF) return file_io_error();
        }
    }
    return BP_TRUE;
}

/* write one char code or a list of char codes into FD */
int b_WRITE_CHAR_CODE_cc(BPLONG FDIndex, BPLONG op) {
    FILE *out_fptr;
    BPLONG op0;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    out_fptr = file_table[FDIndex].fdes;
    if (file_table[FDIndex].mode == 0) {
        bp_exception = output_stream_expected;
        return BP_ERROR;
    }
    DEREF(op);
    op0 = op;
    if (ISINT(op)) {
        if (b_put_char_code(out_fptr, INTVAL(op)) == BP_ERROR) return BP_ERROR;
        return BP_TRUE;
    } else if (ISLIST(op)) {
        BPLONG elm;
        BPLONG_PTR lst_ptr;

        do {
            lst_ptr = (BPLONG_PTR)UNTAGGED_ADDR(op);
            elm = FOLLOW(lst_ptr); DEREF(elm);
            if (ISINT(elm)) {
                if (b_put_char_code(out_fptr, INTVAL(elm)) == BP_ERROR) return BP_ERROR;
            } else {
                bp_exception = c_type_error(et_INTEGER, elm);
                return BP_ERROR;
            }
            op = FOLLOW(lst_ptr+1); DEREF(op);
        } while (ISLIST(op));
        if (op == nil_sym) {
            return BP_TRUE;
        } else {
            bp_exception = c_type_error(et_LIST, op0);
            return BP_ERROR;
        }
    } else {
        if (ISREF(op)) {
            bp_exception = et_INSTANTIATION_ERROR;
            return BP_ERROR;
        }
        bp_exception = c_type_error(et_INTEGER, op);
        return BP_ERROR;
    }
}

/* write a string into FD */
int b_PICAT_PRINT_STRING_cc(BPLONG FDIndex, BPLONG Lst) {
    FILE *out_fptr;
    BPLONG i, len;

    DEREF(FDIndex); FDIndex = INTVAL(FDIndex);
    CHECK_FILE_INDEX(FDIndex);
    DEREF(Lst);
    if (file_table[FDIndex].mode == READ_MODE) {
        bp_exception = output_stream_expected;
        return BP_ERROR;
    }
    out_fptr = file_table[FDIndex].fdes;

    while (ISLIST(Lst)) {
        BPLONG_PTR lst_ptr;
        BPLONG elm;
        SYM_REC_PTR sym_ptr;
        CHAR_PTR ch_ptr;

        lst_ptr = (BPLONG_PTR)UNTAGGED_ADDR(Lst);
        elm = FOLLOW(lst_ptr); DEREF(elm);
        Lst = FOLLOW(lst_ptr+1); DEREF(Lst);
        sym_ptr = GET_ATM_SYM_REC(elm);
        ch_ptr = GET_NAME(sym_ptr);
        len = GET_LENGTH(sym_ptr);
        for (i = 0; i < len; i++) {
            if (putc((unsigned char)*(ch_ptr+i), out_fptr) == EOF) return file_io_error();
        }
    }
    return BP_TRUE;
}

int b_SET_STRING_TO_PARSE_c(BPLONG Str) {
    CHAR_PTR ch_ptr = bp_buf;

    DEREF(Str);
    while (ISLIST(Str)) {
        BPLONG c;
        BPLONG_PTR list_ptr;
        SYM_REC_PTR sym_ptr;

        list_ptr = (BPLONG_PTR)UNTAGGED_ADDR(Str);
        Str = FOLLOW(list_ptr+1); DEREF(Str);
        c = FOLLOW(list_ptr); DEREF(c);
        if (!ISATOM(c)) return BP_FALSE;
        sym_ptr = (SYM_REC_PTR)GET_ATM_SYM_REC(c);
        {
            /* Each element must be one character: a single byte, or one
               UTF-8 encoded character of 2-4 bytes such as 'é'. */
            BPLONG len = GET_LENGTH(sym_ptr);
            CHAR_PTR name = GET_NAME(sym_ptr);
            int lead = (unsigned char)name[0];
            int expected = (lead < 0x80) ? 1 : (lead >= 0xc2 && lead <= 0xdf) ? 2 :
                (lead >= 0xe0 && lead <= 0xef) ? 3 : (lead >= 0xf0 && lead <= 0xf4) ? 4 : 0;
            if (len < 1 || len != expected) return BP_FALSE;
            if (ch_ptr + len >= bp_buf + MAX_STR_LEN) {
                bp_exception = et_STRING_TOO_LONG;
                return BP_ERROR;
            }
            memcpy(ch_ptr, name, len);
            ch_ptr += len;
        }
    }
    if (Str != nil_sym) return BP_FALSE;
    *ch_ptr = '\0';
    string_in = bp_buf;
    lastc = ' ';
    return BP_TRUE;
}
