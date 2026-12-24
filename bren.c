#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <ctype.h>
#include <dirent.h>
#include <sys/types.h>
#include <sys/stat.h>

#define EXIT_OK    0
#define EXIT_FAIL  1
#define EXIT_USAGE 2

struct options {
    int recursive;      /* -r */
    int dry_run;        /* -n */
    int verbose;        /* -v */
    int follow_link;    /* -L */
    int force;          /* -f */
    int ignore_case;    /* -i */
    int hidden;         /* -a */
    int print0;         /* -0 */
    int interactive;    /* --interactive */
    int use_stdin;      /* --stdin */
    int use_null;       /* --null */
};

struct stats {
    int ok;
    int fail;
};

struct reserved {
    char **paths;
    size_t count;
    size_t cap;
};

static const char *progname = "bren";

static void usage(FILE *fp)
{
    fprintf(fp,
        "Usage: bren [options] <old-suffix> <new-suffix> [directory...]\n"
        "\n"
        "Batch rename files by changing their suffix.\n"
        "\n"
        "Options:\n"
        "  -r, --recursive      recurse into subdirectories\n"
        "  -n, --dry-run        print planned renames, do not rename\n"
        "  -v, --verbose        print each rename\n"
        "  -L, --follow-link    process symbolic links themselves\n"
        "  -f, --force          overwrite existing targets\n"
        "  -i, --ignore-case    match old suffix case-insensitively\n"
        "  -a, --hidden         include hidden files and directories\n"
        "  -0, --print0         terminate output records with NUL\n"
        "      --interactive    prompt before overwriting (with -f)\n"
        "      --stdin          read newline-separated paths from stdin\n"
        "      --null           read NUL-separated paths from stdin\n"
        "  -h, --help           show this help and exit\n"
        "      --version        show version and exit\n"
        "\n"
        "Suffixes must start with '.', e.g. .txt .md.\n"
        "Recursion does not follow symbolic link directories.\n"
        "Hidden files are skipped by default in both directory walk and\n"
        "stdin mode; use -a to include them.\n"
        "--interactive only prompts when -f would overwrite an existing\n"
        "target; declining overwrite keeps that target reserved for the\n"
        "rest of the batch, so later files auto-number instead of prompting.\n"
        "Exit status: 0 success, 1 file failure, 2 usage error.\n");
}

static void version(void)
{
    printf("bren 0.1\n");
}

static int usage_error(const char *msg)
{
    fprintf(stderr, "%s: %s\n", progname, msg);
    fprintf(stderr, "Try '%s --help' for more information.\n", progname);
    return EXIT_USAGE;
}

static int valid_suffix(const char *s)
{
    return s && s[0] == '.' && s[1] != '\0';
}

static int add_positional(char ***arr, int *n, int *cap, char *s)
{
    if (*n >= *cap) {
        int ncap = *cap ? *cap * 2 : 8;
        char **tmp = realloc(*arr, (size_t)ncap * sizeof(char *));
        if (!tmp)
            return -1;
        *arr = tmp;
        *cap = ncap;
    }
    (*arr)[(*n)++] = s;
    return 0;
}

static int parse_args(int argc, char **argv, struct options *o,
                      char ***pos_out, int *npos_out)
{
    memset(o, 0, sizeof(*o));

    char **pos = NULL;
    int npos = 0, cap = 0;
    int i = 1;
    int end_opts = 0;

    while (i < argc) {
        char *arg = argv[i];

        if (!end_opts && strcmp(arg, "--") == 0) {
            end_opts = 1;
            i++;
            continue;
        }

        if (!end_opts && arg[0] == '-' && arg[1] != '\0') {
            if (arg[1] == '-') {
                if (strcmp(arg, "--recursive") == 0)        o->recursive = 1;
                else if (strcmp(arg, "--dry-run") == 0)     o->dry_run = 1;
                else if (strcmp(arg, "--verbose") == 0)     o->verbose = 1;
                else if (strcmp(arg, "--follow-link") == 0) o->follow_link = 1;
                else if (strcmp(arg, "--force") == 0)       o->force = 1;
                else if (strcmp(arg, "--ignore-case") == 0) o->ignore_case = 1;
                else if (strcmp(arg, "--hidden") == 0)      o->hidden = 1;
                else if (strcmp(arg, "--print0") == 0)      o->print0 = 1;
                else if (strcmp(arg, "--interactive") == 0) o->interactive = 1;
                else if (strcmp(arg, "--stdin") == 0)       o->use_stdin = 1;
                else if (strcmp(arg, "--null") == 0)        o->use_null = 1;
                else if (strcmp(arg, "--help") == 0) {
                    usage(stdout);
                    exit(EXIT_OK);
                } else if (strcmp(arg, "--version") == 0) {
                    version();
                    exit(EXIT_OK);
                } else {
                    free(pos);
                    return usage_error("unknown option");
                }
            } else {
                for (int j = 1; arg[j] != '\0'; j++) {
                    switch (arg[j]) {
                    case 'r': o->recursive = 1; break;
                    case 'n': o->dry_run = 1; break;
                    case 'v': o->verbose = 1; break;
                    case 'L': o->follow_link = 1; break;
                    case 'f': o->force = 1; break;
                    case 'i': o->ignore_case = 1; break;
                    case 'a': o->hidden = 1; break;
                    case '0': o->print0 = 1; break;
                    case 'h': usage(stdout); exit(EXIT_OK);
                    default:
                        free(pos);
                        return usage_error("unknown option");
                    }
                }
            }
        } else {
            if (add_positional(&pos, &npos, &cap, arg) != 0) {
                free(pos);
                return usage_error("out of memory");
            }
        }
        i++;
    }

    if (npos < 2) {
        free(pos);
        return usage_error("missing suffix arguments");
    }

    const char *old_s = pos[0];
    const char *new_s = pos[1];

    if (!valid_suffix(old_s)) {
        free(pos);
        return usage_error("old suffix must start with '.' and be non-empty");
    }
    if (!valid_suffix(new_s)) {
        free(pos);
        return usage_error("new suffix must start with '.' and be non-empty");
    }
    if (strcmp(old_s, new_s) == 0) {
        free(pos);
        return usage_error("old and new suffix are identical");
    }
    if (o->use_stdin && o->use_null) {
        free(pos);
        return usage_error("--stdin and --null are mutually exclusive");
    }
    if (o->use_stdin || o->use_null) {
        if (npos > 2) {
            free(pos);
            return usage_error("directory arguments cannot be combined with stdin input");
        }
        if (o->recursive) {
            free(pos);
            return usage_error("-r cannot be used with stdin input");
        }
    }
    if (o->interactive && (o->use_stdin || o->use_null)) {
        free(pos);
        return usage_error("--interactive cannot be used with stdin input");
    }

    *pos_out = pos;
    *npos_out = npos;
    return EXIT_OK;
}

/* ---------- suffix matching and target construction ---------- */

static int ends_with(const char *haystack, const char *needle, int ic)
{
    size_t hl = strlen(haystack);
    size_t nl = strlen(needle);
    if (nl > hl)
        return 0;
    const char *h = haystack + (hl - nl);
    if (ic) {
        for (size_t i = 0; i < nl; i++) {
            unsigned char a = (unsigned char)h[i];
            unsigned char b = (unsigned char)needle[i];
            if (tolower(a) != tolower(b))
                return 0;
        }
        return 1;
    }
    return memcmp(h, needle, nl) == 0;
}

static int match_suffix(const char *name, const char *old_suffix, int ic)
{
    if (!ends_with(name, old_suffix, ic))
        return -1;
    size_t sl = strlen(old_suffix);
    size_t nl = strlen(name);
    if (sl >= nl)
        return -1;
    return (int)(nl - sl);
}

static char *path_join(const char *dir, const char *name)
{
    size_t dl = strlen(dir);
    size_t nl = strlen(name);
    int need_sep = (dl > 0 && dir[dl - 1] != '/');
    size_t total = dl + (size_t)need_sep + nl + 1;
    char *out = malloc(total);
    if (!out)
        return NULL;
    memcpy(out, dir, dl);
    if (need_sep)
        out[dl] = '/';
    memcpy(out + dl + (size_t)need_sep, name, nl);
    out[total - 1] = '\0';
    return out;
}

static char *make_target(const char *stem, size_t stem_len,
                         const char *new_suffix, int n)
{
    char numbuf[32];
    size_t npl = 0;
    if (n > 0) {
        int k = snprintf(numbuf, sizeof(numbuf), "-%d", n);
        if (k < 0)
            return NULL;
        npl = (size_t)k;
    }
    size_t sl = strlen(new_suffix);
    size_t total = stem_len + npl + sl + 1;
    char *out = malloc(total);
    if (!out)
        return NULL;
    memcpy(out, stem, stem_len);
    if (npl > 0)
        memcpy(out + stem_len, numbuf, npl);
    memcpy(out + stem_len + npl, new_suffix, sl);
    out[total - 1] = '\0';
    return out;
}

/* ---------- reserved target paths ---------- */

static int reserved_contains(const struct reserved *r, const char *path)
{
    for (size_t i = 0; i < r->count; i++)
        if (strcmp(r->paths[i], path) == 0)
            return 1;
    return 0;
}

static int reserved_add(struct reserved *r, const char *path)
{
    if (reserved_contains(r, path))
        return 0;
    if (r->count >= r->cap) {
        size_t ncap = r->cap ? r->cap * 2 : 16;
        char **tmp = realloc(r->paths, ncap * sizeof(char *));
        if (!tmp)
            return -1;
        r->paths = tmp;
        r->cap = ncap;
    }
    char *copy = strdup(path);
    if (!copy)
        return -1;
    r->paths[r->count++] = copy;
    return 0;
}

static void reserved_free(struct reserved *r)
{
    for (size_t i = 0; i < r->count; i++)
        free(r->paths[i]);
    free(r->paths);
    r->paths = NULL;
    r->count = 0;
    r->cap = 0;
}

#define MAX_NUMBER 1000000

static char *resolve_conflict(const char *dir, const char *stem, size_t stem_len,
                              const char *new_suffix, int force,
                              struct reserved *reserved)
{
    struct stat st;
    for (int n = 0; n < MAX_NUMBER; n++) {
        char *cand = make_target(stem, stem_len, new_suffix, n);
        if (!cand)
            return NULL;
        char *full = path_join(dir, cand);
        if (!full) {
            free(cand);
            return NULL;
        }
        int exists = (lstat(full, &st) == 0);
        int in_reserved = reserved_contains(reserved, full);
        if (in_reserved || (exists && !force)) {
            free(full);
            free(cand);
            continue;
        }
        if (reserved_add(reserved, full) != 0) {
            free(full);
            free(cand);
            return NULL;
        }
        free(full);
        return cand;
    }
    return NULL;
}

/* ---------- single-file processing and execution ---------- */

static void print_record(const char *path, int print0)
{
    if (print0) {
        fputs(path, stdout);
        fputc('\0', stdout);
    } else {
        printf("%s\n", path);
    }
}

static int process_file(const char *dir, const char *name, int stem_len,
                        const struct options *o,
                        const char *new_suffix, struct stats *st,
                        struct reserved *reserved, int error_on_dir)
{
    char *src_full = path_join(dir, name);
    if (!src_full) {
        st->fail++;
        return -1;
    }

    struct stat lst;
    if (lstat(src_full, &lst) != 0) {
        fprintf(stderr, "%s: cannot stat '%s': %s\n",
                progname, src_full, strerror(errno));
        free(src_full);
        st->fail++;
        return -1;
    }

    if (S_ISDIR(lst.st_mode)) {
        if (error_on_dir) {
            fprintf(stderr, "%s: '%s' is a directory\n", progname, src_full);
            st->fail++;
            free(src_full);
            return -1;
        }
        free(src_full);
        return 0;
    }
    if (S_ISLNK(lst.st_mode)) {
        if (!o->follow_link) {
            free(src_full);
            return 0;
        }
    } else if (!S_ISREG(lst.st_mode)) {
        free(src_full);
        return 0;
    }

    /* No-op check: if the unnumbered target equals the source itself,
       there is nothing to do. This also prevents -f from overwriting
       a file with itself and prevents -i from renumbering self-matches. */
    char *natural = make_target(name, (size_t)stem_len, new_suffix, 0);
    if (!natural) {
        st->fail++;
        free(src_full);
        return -1;
    }
    char *natural_full = path_join(dir, natural);
    int is_noop = natural_full && strcmp(natural_full, src_full) == 0;
    free(natural);
    free(natural_full);
    if (is_noop) {
        free(src_full);
        return 0;
    }

    char *target = resolve_conflict(dir, name, (size_t)stem_len, new_suffix,
                                    o->force, reserved);
    if (!target) {
        fprintf(stderr, "%s: cannot resolve target for '%s'\n", progname, src_full);
        free(src_full);
        st->fail++;
        return -1;
    }

    char *target_full = path_join(dir, target);
    if (!target_full) {
        free(src_full);
        free(target);
        st->fail++;
        return -1;
    }

    if (o->dry_run) {
        print_record(target_full, o->print0);
        free(src_full);
        free(target_full);
        free(target);
        st->ok++;
        return 0;
    }

    if (o->interactive && o->force) {
        struct stat tst;
        if (lstat(target_full, &tst) == 0) {
            fprintf(stderr, "%s: overwrite '%s'? (y/N) ", progname, target_full);
            fflush(stderr);
            char ans[16];
            int yes = (fgets(ans, sizeof(ans), stdin) != NULL) &&
                      (ans[0] == 'y' || ans[0] == 'Y');
            if (!yes) {
                /* Keep the target reserved for the rest of the batch:
                   declining an overwrite means "do not touch this target",
                   so later files auto-number instead of prompting again. */
                free(src_full);
                free(target_full);
                free(target);
                return 0;
            }
        }
    }

    if (rename(src_full, target_full) != 0) {
        fprintf(stderr, "%s: cannot rename '%s' to '%s': %s\n",
                progname, src_full, target_full, strerror(errno));
        free(src_full);
        free(target_full);
        free(target);
        st->fail++;
        return -1;
    }

    if (o->verbose)
        print_record(target_full, o->print0);

    free(src_full);
    free(target_full);
    free(target);
    st->ok++;
    return 0;
}

/* ---------- deterministic directory walk ---------- */

static int cmp_name(const void *a, const void *b)
{
    const char *sa = *(const char * const *)a;
    const char *sb = *(const char * const *)b;
    return strcmp(sa, sb);
}

static char **collect_entries(const char *dir, size_t *count)
{
    *count = 0;
    DIR *d = opendir(dir);
    if (!d)
        return NULL;

    char **arr = NULL;
    size_t n = 0, cap = 0;
    struct dirent *de;

    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        if (n >= cap) {
            size_t ncap = cap ? cap * 2 : 16;
            char **tmp = realloc(arr, ncap * sizeof(char *));
            if (!tmp) {
                for (size_t i = 0; i < n; i++) free(arr[i]);
                free(arr);
                closedir(d);
                errno = ENOMEM;
                return NULL;
            }
            arr = tmp;
            cap = ncap;
        }
        char *copy = strdup(de->d_name);
        if (!copy) {
            for (size_t i = 0; i < n; i++) free(arr[i]);
            free(arr);
            closedir(d);
            errno = ENOMEM;
            return NULL;
        }
        arr[n++] = copy;
    }
    closedir(d);

    if (n > 1)
        qsort(arr, n, sizeof(char *), cmp_name);

    *count = n;
    return arr;
}

static int process_dir(const char *dir, const struct options *o,
                       const char *old_suffix, const char *new_suffix,
                       struct stats *st, struct reserved *reserved)
{
    size_t n = 0;
    char **names = collect_entries(dir, &n);
    if (!names) {
        fprintf(stderr, "%s: cannot open '%s': %s\n",
                progname, dir, strerror(errno));
        st->fail++;
        return -1;
    }

    for (size_t i = 0; i < n; i++) {
        const char *name = names[i];

        if (!o->hidden && name[0] == '.')
            continue;

        char *full = path_join(dir, name);
        if (!full) {
            st->fail++;
            continue;
        }

        struct stat lst;
        if (lstat(full, &lst) != 0) {
            fprintf(stderr, "%s: cannot stat '%s': %s\n",
                    progname, full, strerror(errno));
            st->fail++;
            free(full);
            continue;
        }

        if (S_ISDIR(lst.st_mode)) {
            if (o->recursive)
                process_dir(full, o, old_suffix, new_suffix, st, reserved);
            free(full);
            continue;
        }

        int stem_len = match_suffix(name, old_suffix, o->ignore_case);
        if (stem_len >= 0)
            process_file(dir, name, stem_len, o, new_suffix, st, reserved, 0);

        free(full);
    }

    for (size_t i = 0; i < n; i++)
        free(names[i]);
    free(names);
    return 0;
}

/* ---------- stdin pipeline mode ---------- */

static int split_path(const char *path, char **dir_out, char **name_out)
{
    const char *slash = strrchr(path, '/');
    if (!slash) {
        *dir_out = strdup("");
        *name_out = strdup(path);
    } else if (slash == path) {
        *dir_out = strdup("/");
        *name_out = strdup(slash + 1);
    } else {
        size_t dlen = (size_t)(slash - path);
        *dir_out = malloc(dlen + 1);
        if (*dir_out) {
            memcpy(*dir_out, path, dlen);
            (*dir_out)[dlen] = '\0';
        }
        *name_out = strdup(slash + 1);
    }
    if (!*dir_out || !*name_out) {
        free(*dir_out);
        free(*name_out);
        *dir_out = NULL;
        *name_out = NULL;
        return -1;
    }
    return 0;
}

static int process_path(const char *path, const struct options *o,
                        const char *old_suffix, const char *new_suffix,
                        struct stats *st, struct reserved *reserved)
{
    if (path[0] == '\0')
        return 0;

    char *dir = NULL, *name = NULL;
    if (split_path(path, &dir, &name) != 0) {
        st->fail++;
        return -1;
    }

    if (name[0] == '\0' || strcmp(name, ".") == 0 || strcmp(name, "..") == 0) {
        free(dir);
        free(name);
        return 0;
    }

    /* Hidden filter applies to stdin mode too: consistent with directory walk. */
    if (!o->hidden && name[0] == '.') {
        free(dir);
        free(name);
        return 0;
    }

    int stem_len = match_suffix(name, old_suffix, o->ignore_case);
    if (stem_len < 0) {
        free(dir);
        free(name);
        return 0;
    }

    int rc = process_file(dir, name, stem_len, o, new_suffix, st, reserved, 1);
    free(dir);
    free(name);
    return rc;
}

static int read_stdin_stream(const struct options *o,
                             const char *old_suffix, const char *new_suffix,
                             struct stats *st, struct reserved *reserved)
{
    int delim = o->use_null ? '\0' : '\n';
    char *line = NULL;
    size_t cap = 0;
    ssize_t len;

    while ((len = getdelim(&line, &cap, delim, stdin)) != -1) {
        if (len > 0 && line[len - 1] == (char)delim)
            line[len - 1] = '\0';

        if (line[0] == '\0')
            continue;

        process_path(line, o, old_suffix, new_suffix, st, reserved);
    }

    if (ferror(stdin)) {
        fprintf(stderr, "%s: read error on stdin: %s\n",
                progname, strerror(errno));
        st->fail++;
    }

    free(line);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 0 && argv[0]) {
        const char *slash = strrchr(argv[0], '/');
        progname = slash ? slash + 1 : argv[0];
    }

    struct options o;
    char **pos = NULL;
    int npos = 0;

    int rc = parse_args(argc, argv, &o, &pos, &npos);
    if (rc != EXIT_OK)
        return rc;

    struct reserved reserved = {0};
    struct stats st = {0, 0};

    if (o.use_stdin || o.use_null) {
        read_stdin_stream(&o, pos[0], pos[1], &st, &reserved);
    } else if (npos > 2) {
        for (int i = 2; i < npos; i++)
            process_dir(pos[i], &o, pos[0], pos[1], &st, &reserved);
    } else {
        process_dir(".", &o, pos[0], pos[1], &st, &reserved);
    }

    reserved_free(&reserved);
    free(pos);
    return st.fail > 0 ? EXIT_FAIL : EXIT_OK;
}
