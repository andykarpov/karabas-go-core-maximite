/* karabas: the FSIO calls of Files.c (kg_fsio.h) on FatFs (fatfs/, ChaN) over drive B: = the SD card image in slot 0
   of mm_blk (kg_blk.c). As the MDD file system of the Maximite: 8.3 names, '\' in paths, one current directory, the
   error numbers of MDD (FSerror(): Files.c maps them with its ErrorMap), a search = FindFirst / FindNext. */
#include <string.h>
#include <ctype.h>
#include "kg_fsio.h"
#include "kg_blk.h"
#include "fatfs/ff.h"
#include "fatfs/diskio.h"

/* the MDD error numbers (the order of its FSerror codes, as the comments of ErrorMap in Files.c) */
enum { E_OK = 0, E_NOCARD = 2, E_FORMAT = 3, E_UNINIT = 7, E_READ = 8, E_WRITE = 9, E_CORRUPT = 13,
       E_NOFILE = 11, E_NODIR = 12, E_NAME = 18, E_EXISTS = 17, E_KILLDIR = 19, E_FULL = 21, E_NOTEMPTY = 22,
       E_WP = 24, E_INVAL = 31, E_TOOMANY = 32 };
static int fs_err;
static int mdd(FRESULT r) {
    switch (r) {
    case FR_OK: return E_OK;
    case FR_DISK_ERR: case FR_TIMEOUT: return E_READ;
    case FR_INT_ERR: return E_CORRUPT;
    case FR_NOT_READY: case FR_INVALID_DRIVE: return E_NOCARD;
    case FR_NO_FILE: return E_NOFILE;
    case FR_NO_PATH: return E_NODIR;
    case FR_INVALID_NAME: return E_NAME;
    case FR_DENIED: return E_FULL;
    case FR_EXIST: return E_EXISTS;
    case FR_WRITE_PROTECTED: return E_WP;
    case FR_NO_FILESYSTEM: return E_FORMAT;
    case FR_INVALID_PARAMETER: return E_INVAL;
    case FR_LOCKED: case FR_NOT_ENOUGH_CORE: case FR_TOO_MANY_OPEN_FILES: return E_TOOMANY;
    default: return E_UNINIT;
    }
}
static int fail(FRESULT r) { fs_err = mdd(r); return r == FR_OK ? 0 : -1; }

/* ------------------------------------------------------------------ the disk (diskio.h of FatFs) */

DSTATUS disk_status(BYTE pdrv) { return (pdrv == 0 && blk_size(BLK_SD)) ? (blk_wp(BLK_SD) ? STA_PROTECT : 0) : STA_NOINIT | STA_NODISK; }
DSTATUS disk_initialize(BYTE pdrv) { return disk_status(pdrv); }
DRESULT disk_read(BYTE pdrv, BYTE *buf, LBA_t sector, UINT count) {
    if (pdrv) return RES_PARERR;
    for (UINT i = 0; i < count; i++) if (blk_read(BLK_SD, sector + i, buf + 512 * i) < 0) return RES_ERROR;
    return RES_OK;
}
DRESULT disk_write(BYTE pdrv, const BYTE *buf, LBA_t sector, UINT count) {
    if (pdrv) return RES_PARERR;
    if (blk_wp(BLK_SD)) return RES_WRPRT;
    for (UINT i = 0; i < count; i++) if (blk_write(BLK_SD, sector + i, buf + 512 * i) < 0) return RES_ERROR;
    return RES_OK;
}
DRESULT disk_ioctl(BYTE pdrv, BYTE cmd, void *buf) {
    if (pdrv) return RES_PARERR;
    switch (cmd) {
    case CTRL_SYNC: return RES_OK;
    case GET_SECTOR_COUNT: *(LBA_t *)buf = blk_size(BLK_SD); return RES_OK;
    case GET_SECTOR_SIZE: *(WORD *)buf = 512; return RES_OK;
    case GET_BLOCK_SIZE: *(DWORD *)buf = 1; return RES_OK;
    }
    return RES_PARERR;
}

/* ------------------------------------------------------------------ names */

#define PATHMAX 256
/* a path of MMBasic ("B:\DIR\FILE.BAS", "..\X") -> FatFs ("/DIR/FILE.BAS") */
static void path(char *out, const char *in) {
    if (in[0] && in[1] == ':') in += 2;
    int n = 0;
    for (; *in && n < PATHMAX - 1; in++) out[n++] = *in == '\\' ? '/' : *in;
    out[n] = 0;
}

/* the wildcards of a search ("*.*" = everything, also a name without an extension) */
static int glob(const char *p, const char *s) {
    for (; *p; p++, s++) {
        if (*p == '*') { for (;;) { if (glob(p + 1, s)) return 1; if (!*s) return 0; s++; } }
        if (!*s) return 0;
        if (*p != '?' && toupper((unsigned char)*p) != toupper((unsigned char)*s)) return 0;
    }
    return !*s;
}
static int match(const char *pat, const char *name) {
    char n[16];
    strncpy(n, name, 13); n[13] = 0;
    if (strchr(pat, '.') && !strchr(n, '.')) strcat(n, ".");
    return glob(pat, n);
}

/* ------------------------------------------------------------------ the volume */

static FATFS vol;
#define NFILE 12                    /* the 10 file numbers of MMBasic, COPY / RENAME */
typedef struct { FSFILE f; FIL fil; int used, open; char path[PATHMAX]; } kfile_t;
static kfile_t files[NFILE];

int MDD_MediaDetect(void) { return blk_size(BLK_SD) != 0; }
int FSInit(void) {
    for (int i = 0; i < NFILE; i++) files[i].used = files[i].open = 0;   /* the file table of MMBasic was emptied */
    f_mount(NULL, "", 0);
    if (fail(f_mount(&vol, "", 1)) < 0) return 0;
    return 1;
}

/* ------------------------------------------------------------------ files */

static void sync_fields(kfile_t *k) { k->f.size = (unsigned long)f_size(&k->fil); k->f.seek = (unsigned long)f_tell(&k->fil); }

FSFILE *FSfopen(const char *name, const char *mode) {
    kfile_t *k = NULL;
    for (int i = 0; i < NFILE; i++) if (!files[i].used) { k = &files[i]; break; }
    if (!k) { fs_err = E_TOOMANY; return NULL; }
    BYTE m = mode[0] == 'r' ? FA_READ : mode[0] == 'w' ? (FA_CREATE_ALWAYS | FA_WRITE) : (FA_OPEN_APPEND | FA_WRITE);
    if (strchr(mode, '+')) m |= FA_READ | FA_WRITE;
    path(k->path, name);
    if (fail(f_open(&k->fil, k->path, m)) < 0) return NULL;
    k->used = k->open = 1;
    k->f.priv = k;
    k->f.attributes = 0;
    sync_fields(k);
    return &k->f;
}
int FSfclose(FSFILE *f) {
    if (!f) return -1;
    kfile_t *k = (kfile_t *)f->priv;
    int r = 0;
    if (k->open) r = fail(f_close(&k->fil));
    else fs_err = 0;
    k->used = k->open = 0;
    return r;
}
size_t FSfread(void *p, size_t size, size_t n, FSFILE *f) {
    kfile_t *k = (kfile_t *)f->priv;
    if (!k->open || !size) { fs_err = E_INVAL; return 0; }
    UINT got = 0;
    fail(f_read(&k->fil, p, (UINT)(size * n), &got));
    sync_fields(k);
    return got / size;
}
size_t FSfwrite(const void *p, size_t size, size_t n, FSFILE *f) {
    kfile_t *k = (kfile_t *)f->priv;
    if (!k->open || !size) { fs_err = E_INVAL; return 0; }
    UINT put = 0;
    FRESULT r = f_write(&k->fil, p, (UINT)(size * n), &put);
    if (r == FR_OK && put < size * n) fs_err = E_FULL;
    else fail(r);
    sync_fields(k);
    return put / size;
}
int FSfeof(FSFILE *f) { kfile_t *k = (kfile_t *)f->priv; return !k->open || f_eof(&k->fil); }
int FSfseek(FSFILE *f, long off, int whence) {
    kfile_t *k = (kfile_t *)f->priv;
    long pos = whence == SEEK_CUR ? (long)f_tell(&k->fil) + off : whence == SEEK_END ? (long)f_size(&k->fil) + off : off;
    if (!k->open || pos < 0 || pos > (long)f_size(&k->fil)) { fs_err = E_INVAL; return -1; }
    int r = fail(f_lseek(&k->fil, (FSIZE_t)pos));
    sync_fields(k);
    return r;
}
/* RENAME of Files.c: the file is open (FSfopen "r"), FSfclose follows */
int FSrename(const char *newname, FSFILE *f) {
    kfile_t *k = (kfile_t *)f->priv;
    char np[PATHMAX];
    if (k->open) { f_close(&k->fil); k->open = 0; }
    path(np, newname);
    return fail(f_rename(k->path, np));
}
int FSremove(const char *name) {
    char p[PATHMAX];
    FILINFO fi;
    path(p, name);
    if (f_stat(p, &fi) == FR_OK && (fi.fattrib & AM_DIR)) { fs_err = E_KILLDIR; return -1; }
    return fail(f_unlink(p));
}

/* ------------------------------------------------------------------ directories */

int FSmkdir(char *dir) { char p[PATHMAX]; path(p, dir); return fail(f_mkdir(p)); }
int FSrmdir(char *dir, unsigned char rmsubdirs) {
    (void)rmsubdirs;
    char p[PATHMAX];
    path(p, dir);
    FILINFO fi;
    if (f_stat(p, &fi) != FR_OK || !(fi.fattrib & AM_DIR)) { fs_err = E_NODIR; return -1; }
    FRESULT r = f_unlink(p);
    if (r == FR_DENIED) { fs_err = E_NOTEMPTY; return -1; }
    return fail(r);
}
int FSchdir(char *dir) {
    char p[PATHMAX];
    path(p, dir);
    FRESULT r = f_chdir(p);
    if (r == FR_NO_FILE) r = FR_NO_PATH;
    return fail(r);
}
char *FSgetcwd(char *out, int len) {
    if (!out || len < 2) return out;
    if (f_getcwd(out, (UINT)len) != FR_OK) { out[0] = '/'; out[1] = 0; }
    fs_err = 0;
    for (char *q = out; *q; q++) if (*q == '/') *q = '\\';
    return out;
}

/* ------------------------------------------------------------------ searches */

/* a search per SearchRec of the caller (the DIR$ sequence goes on while OPEN checks a name with its own) */
#define NSEARCH 3
typedef struct { SearchRec *rec; DIR dir; char pat[16]; unsigned attr; int open, age; } search_t;
static search_t srch[NSEARCH];
static int sage;

static int search_next(search_t *s) {
    FILINFO fi;
    for (;;) {
        FRESULT r = f_readdir(&s->dir, &fi);
        if (r != FR_OK) { fail(r); return -1; }
        if (!fi.fname[0]) { fs_err = 0; return -1; }               /* no more */
        int isdir = (fi.fattrib & AM_DIR) != 0;
        if (isdir && !(s->attr & ATTR_DIRECTORY)) continue;
        if (!isdir && !(s->attr & ~(unsigned)ATTR_DIRECTORY & ATTR_MASK)) continue;
        if (!match(s->pat, fi.fname)) continue;
        SearchRec *rec = s->rec;
        strncpy(rec->filename, fi.fname, 12); rec->filename[12] = 0;
        rec->attributes = fi.fattrib;
        rec->filesize = (unsigned long)fi.fsize;
        rec->timestamp = ((unsigned long)fi.fdate << 16) | fi.ftime;
        fs_err = 0;
        return 0;
    }
}

int FindFirst(const char *name, unsigned int attr, SearchRec *rec) {
    search_t *s = NULL;
    for (int i = 0; i < NSEARCH; i++) if (srch[i].open && srch[i].rec == rec) s = &srch[i];
    if (!s) { s = &srch[0]; for (int i = 1; i < NSEARCH; i++) if (srch[i].age < s->age) s = &srch[i]; }
    if (s->open) { f_closedir(&s->dir); s->open = 0; }
    s->rec = rec; s->attr = attr; s->age = ++sage;
    char p[PATHMAX];
    path(p, name);
    char *slash = strrchr(p, '/');
    const char *pat = p;
    if (slash) { *slash = 0; pat = slash + 1; }
    strncpy(s->pat, *pat ? pat : "*", sizeof s->pat - 1); s->pat[sizeof s->pat - 1] = 0;
    if (attr == ATTR_VOLUME) {                                      /* DIR$(..., VOL): the label */
        char label[24];
        if (fail(f_getlabel("", label, NULL)) < 0 || !label[0]) { fs_err = 0; return -1; }
        strncpy(rec->filename, label, 12); rec->filename[12] = 0;
        rec->attributes = ATTR_VOLUME; rec->filesize = 0; rec->timestamp = 0;
        return 0;
    }
    if (fail(f_opendir(&s->dir, slash ? (p[0] ? p : "/") : "")) < 0) return -1;
    s->open = 1;
    return search_next(s);
}
int FindNext(SearchRec *rec) {
    for (int i = 0; i < NSEARCH; i++) if (srch[i].open && srch[i].rec == rec) return search_next(&srch[i]);
    fs_err = 0;
    return -1;
}

int FSerror(void) { return fs_err; }
