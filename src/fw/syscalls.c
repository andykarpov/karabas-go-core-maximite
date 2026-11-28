/* Ф0 bench: newlib system calls. Console = MMIO UART; one read-only file (the .bas the sim loaded at
   FILE_BASE, any name ending in .BAS); everything else fails cleanly. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/times.h>
#include "mmio.h"

#ifndef KG_HW
char *kg_argv[] = { "mmb", "BENCH.BAS", 0 };
#endif

extern char __heap_start[], __heap_end[];
static char *brk_ptr = __heap_start;
void *_sbrk(ptrdiff_t incr) {
    char *old = brk_ptr;
    if (brk_ptr + incr > __heap_end) { errno = ENOMEM; return (void *)-1; }
    brk_ptr += incr;
    return old;
}

#define FILE_FD 3
static uint32_t file_pos; static int file_open;
static int is_bas(const char *n) { size_t l = strlen(n); return l > 4 && !strcasecmp(n + l - 4, ".bas"); }

#ifdef KG_HW
void kg_con_putc(int c);                    /* kg_hw.c: the USB serial and the screen */
#endif
int _write(int fd, const char *buf, int len) {
    if (fd != 1 && fd != 2) { errno = EBADF; return -1; }
#ifdef KG_HW
    for (int i = 0; i < len; i++) kg_con_putc((uint8_t)buf[i]);
#else
    for (int i = 0; i < len; i++) MMIO_UART = (uint8_t)buf[i];
#endif
    return len;
}
int _read(int fd, char *buf, int len) {
    if (fd == 0) { int n = 0; while (n < len) { int c = (int)MMIO_UART_IN; if (c < 0) break; buf[n++] = (char)c; if (c == '\n') break; } return n; }
    if (fd != FILE_FD || !file_open) { errno = EBADF; return -1; }
    uint32_t sz = MMIO_FILESIZE;
    if (file_pos >= sz) return 0;
    if ((uint32_t)len > sz - file_pos) len = (int)(sz - file_pos);
    memcpy(buf, (const char *)FILE_BASE + file_pos, len);
    file_pos += len;
    return len;
}
int _open(const char *name, int flags, int mode) {
    (void)mode;
    if ((flags & 3) == O_RDONLY && is_bas(name) && MMIO_FILESIZE && !file_open) { file_pos = 0; file_open = 1; return FILE_FD; }
    errno = ENOENT; return -1;
}
int _close(int fd) { if (fd == FILE_FD) file_open = 0; return 0; }
int _lseek(int fd, int off, int whence) {
    if (fd != FILE_FD) return 0;
    uint32_t sz = MMIO_FILESIZE;
    file_pos = whence == SEEK_SET ? (uint32_t)off : whence == SEEK_CUR ? file_pos + off : sz + off;
    return (int)file_pos;
}
int _fstat(int fd, struct stat *st) { memset(st, 0, sizeof *st); st->st_mode = fd < 3 ? S_IFCHR : S_IFREG; if (fd == FILE_FD) st->st_size = MMIO_FILESIZE; return 0; }
int _stat(const char *n, struct stat *st) { memset(st, 0, sizeof *st); if (is_bas(n) && MMIO_FILESIZE) { st->st_mode = S_IFREG; st->st_size = MMIO_FILESIZE; return 0; } errno = ENOENT; return -1; }
int _isatty(int fd) { return fd < 3; }
void _exit(int code) { MMIO_EXIT = (uint32_t)code; for (;;) ; }
int _kill(int pid, int sig) { (void)pid; (void)sig; errno = EINVAL; return -1; }
int _getpid(void) { return 1; }
int _unlink(const char *n) { (void)n; errno = EROFS; return -1; }
int _link(const char *a, const char *b) { (void)a; (void)b; errno = EROFS; return -1; }
int _rename(const char *a, const char *b) { (void)a; (void)b; errno = EROFS; return -1; }
int rename(const char *a, const char *b) { return _rename(a, b); }
int mkdir(const char *p, mode_t m) { (void)p; (void)m; errno = EROFS; return -1; }
int rmdir(const char *p) { (void)p; errno = EROFS; return -1; }
int chdir(const char *p) { (void)p; return 0; }
char *getcwd(char *b, size_t n) { if (n < 2) return 0; strcpy(b, "/"); return b; }
clock_t _times(struct tms *t) { uint32_t ms = MMIO_MS; if (t) { memset(t, 0, sizeof *t); t->tms_utime = ms; } return ms; }
int _gettimeofday(struct timeval *tv, void *tz) { (void)tz; uint32_t ms = MMIO_MS; tv->tv_sec = ms / 1000; tv->tv_usec = (ms % 1000) * 1000; return 0; }
int fsync(int fd) { (void)fd; return 0; }
