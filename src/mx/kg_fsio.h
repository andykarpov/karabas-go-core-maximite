/* karabas: the file system interface the Maximite Files.c uses (the calls of Microchip's MDD FSIO, not its
   code: its licence is for Microchip parts only), implemented by kg_fsio.c on the board's storage.
   Ф2: no card (MDD_MediaDetect 0); Ф3: the SD card through the firmware. */
#pragma once
#include "kg_pic32.h"
#define ATTR_READ_ONLY 0x01
#define ATTR_HIDDEN    0x02
#define ATTR_SYSTEM    0x04
#define ATTR_VOLUME    0x08
#define ATTR_DIRECTORY 0x10
#define ATTR_ARCHIVE   0x20
#define ATTR_MASK      0x3f
#define NBRERRMSG 17                 /* the file error messages of Files.c (FErrorMsg) */
typedef struct {
	unsigned long size;          /* bytes in the file */
	unsigned long seek;          /* the position (0 = the start) */
	unsigned char attributes;
	void *priv;                  /* kg_fsio.c */
} FSFILE;
typedef struct {
	char filename[13];           /* 8.3 */
	unsigned char attributes;
	unsigned long filesize;
	unsigned long timestamp;
	void *priv;
} SearchRec;
int MDD_MediaDetect(void);
int FSInit(void);
FSFILE *FSfopen(const char *name, const char *mode);
int FSfclose(FSFILE *f);
size_t FSfread(void *p, size_t size, size_t n, FSFILE *f);
size_t FSfwrite(const void *p, size_t size, size_t n, FSFILE *f);
int FSfeof(FSFILE *f);
int FSfseek(FSFILE *f, long off, int whence);
int FSremove(const char *name);
int FSrename(const char *newname, FSFILE *f);
int FSmkdir(char *path);
int FSrmdir(char *path, unsigned char rmsubdirs);
int FSchdir(char *path);
char *FSgetcwd(char *path, int len);
int FindFirst(const char *name, unsigned int attr, SearchRec *rec);
int FindNext(SearchRec *rec);
int FSerror(void);
