/* karabas: the FSIO calls of Files.c (kg_fsio.h). Ф2: no card. Ф3: the SD card through the firmware. */
#include "kg_fsio.h"
static int fs_err;
int MDD_MediaDetect(void) { return 0; }
int FSInit(void) { fs_err = 1; return 0; }
FSFILE *FSfopen(const char *name, const char *mode) { (void)name; (void)mode; fs_err = 1; return NULL; }
int FSfclose(FSFILE *f) { (void)f; return -1; }
size_t FSfread(void *p, size_t size, size_t n, FSFILE *f) { (void)p; (void)size; (void)n; (void)f; return 0; }
size_t FSfwrite(const void *p, size_t size, size_t n, FSFILE *f) { (void)p; (void)size; (void)n; (void)f; return 0; }
int FSfeof(FSFILE *f) { (void)f; return 1; }
int FSfseek(FSFILE *f, long off, int whence) { (void)f; (void)off; (void)whence; return -1; }
int FSremove(const char *name) { (void)name; return -1; }
int FSrename(const char *newname, FSFILE *f) { (void)newname; (void)f; return -1; }
int FSmkdir(char *path) { (void)path; return -1; }
int FSrmdir(char *path, unsigned char rmsubdirs) { (void)path; (void)rmsubdirs; return -1; }
int FSchdir(char *path) { (void)path; return -1; }
char *FSgetcwd(char *path, int len) { if (path && len > 1) { path[0] = '\\'; path[1] = 0; } return path; }
int FindFirst(const char *name, unsigned int attr, SearchRec *rec) { (void)name; (void)attr; (void)rec; return -1; }
int FindNext(SearchRec *rec) { (void)rec; return -1; }
int FSerror(void) { return fs_err; }
