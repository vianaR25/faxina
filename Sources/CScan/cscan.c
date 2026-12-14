#include "cscan.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

#define TAM (256 * 1024)
static _Thread_local char *buffer = NULL;

static int listar_lento(int fd, cs_cb cb, void *ctx) {
    DIR *d = fdopendir(fd);
    if (!d) { int e = errno; close(fd); return e; }
    struct stat raiz;
    if (fstat(dirfd(d), &raiz)) raiz.st_dev = 0;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        struct stat s;
        if (fstatat(dirfd(d), e->d_name, &s, AT_SYMLINK_NOFOLLOW)) continue;
        cs_entry r = {0};
        r.name = e->d_name;
        r.type = S_ISREG(s.st_mode) ? CS_ARQUIVO : S_ISDIR(s.st_mode) ? CS_PASTA : S_ISLNK(s.st_mode) ? CS_LINK : CS_OUTRO;
        r.is_mount = s.st_dev != raiz.st_dev;
        r.flags = s.st_flags; r.nlink = s.st_nlink; r.fileid = s.st_ino;
        r.alloc = (int64_t)s.st_blocks * 512; r.logical = s.st_size;
        r.mtime = s.st_mtimespec.tv_sec; r.atime = s.st_atimespec.tv_sec;
        cb(ctx, &r);
    }
    closedir(d);
    return 0;
}

int cs_list(const char *path, cs_cb cb, void *ctx) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return errno;
    if (!buffer && !(buffer = malloc(TAM))) { close(fd); return ENOMEM; }

    struct attrlist al = {0};
    al.bitmapcount = ATTR_BIT_MAP_COUNT;
    al.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_ERROR | ATTR_CMN_OBJTYPE |
                    ATTR_CMN_MODTIME | ATTR_CMN_ACCTIME | ATTR_CMN_FLAGS | ATTR_CMN_FILEID;
    al.dirattr = ATTR_DIR_MOUNTSTATUS;
    al.fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_TOTALSIZE | ATTR_FILE_ALLOCSIZE;

    int primeira = 1;
    for (;;) {
        int n = getattrlistbulk(fd, &al, buffer, TAM, 0);
        if (n < 0) {
            int e = errno;
            if (e == EINTR) continue;
            if (primeira && (e == ENOTSUP || e == EINVAL)) return listar_lento(fd, cb, ctx);
            close(fd);
            return e;
        }
        primeira = 0;
        if (n == 0) break;
        char *reg = buffer;
        for (int i = 0; i < n; i++) {
            char *p = reg;
            uint32_t len; memcpy(&len, p, 4); p += 4;
            attribute_set_t ret; memcpy(&ret, p, sizeof ret); p += sizeof ret;
            reg += len;
            uint32_t erro = 0;
            if (ret.commonattr & ATTR_CMN_ERROR) { memcpy(&erro, p, 4); p += 4; }
            cs_entry e = {0};
            e.nlink = 1;
            if (ret.commonattr & ATTR_CMN_NAME) {
                attrreference_t ref; memcpy(&ref, p, sizeof ref);
                e.name = p + ref.attr_dataoffset; p += sizeof ref;
            }
            if (erro || !e.name) continue;
            if (ret.commonattr & ATTR_CMN_OBJTYPE) {
                fsobj_type_t t; memcpy(&t, p, sizeof t); p += sizeof t;
                e.type = t == VREG ? CS_ARQUIVO : t == VDIR ? CS_PASTA : t == VLNK ? CS_LINK : CS_OUTRO;
            }
            if (ret.commonattr & ATTR_CMN_MODTIME) { struct timespec t; memcpy(&t, p, sizeof t); p += sizeof t; e.mtime = t.tv_sec; }
            if (ret.commonattr & ATTR_CMN_ACCTIME) { struct timespec t; memcpy(&t, p, sizeof t); p += sizeof t; e.atime = t.tv_sec; }
            if (ret.commonattr & ATTR_CMN_FLAGS) { memcpy(&e.flags, p, 4); p += 4; }
            if (ret.commonattr & ATTR_CMN_FILEID) { memcpy(&e.fileid, p, 8); p += 8; }
            if (ret.dirattr & ATTR_DIR_MOUNTSTATUS) {
                uint32_t m; memcpy(&m, p, 4); p += 4;
                e.is_mount = (m & DIR_MNTSTATUS_MNTPOINT) != 0;
            }
            if (ret.fileattr & ATTR_FILE_LINKCOUNT) { memcpy(&e.nlink, p, 4); p += 4; }
            if (ret.fileattr & ATTR_FILE_TOTALSIZE) { memcpy(&e.logical, p, 8); p += 8; }
            if (ret.fileattr & ATTR_FILE_ALLOCSIZE) { memcpy(&e.alloc, p, 8); p += 8; }
            cb(ctx, &e);
        }
    }
    close(fd);
    return 0;
}

int cs_no_materialize(void) {
    return setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                          IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
}

uint64_t cs_clone_id(const char *path) {
    struct attrlist al = {0};
    al.bitmapcount = ATTR_BIT_MAP_COUNT;
    al.commonattr = ATTR_CMN_RETURNED_ATTRS;
    al.forkattr = ATTR_CMNEXT_CLONEID;
    struct { uint32_t len; attribute_set_t ret; uint64_t id; } __attribute__((packed)) r;
    memset(&r, 0, sizeof r);
    if (getattrlist(path, &al, &r, sizeof r, FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)) return 0;
    return (r.ret.forkattr & ATTR_CMNEXT_CLONEID) ? r.id : 0;
}

int cs_proc_cwd(int pid, char *out, int len) {
    struct proc_vnodepathinfo v;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, sizeof v) <= 0) return -1;
    strlcpy(out, v.pvi_cdir.vip_path, len);
    return 0;
}

uint64_t cs_proc_footprint(int pid) {
    struct rusage_info_v2 r;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&r)) return 0;
    return r.ri_phys_footprint;
}
