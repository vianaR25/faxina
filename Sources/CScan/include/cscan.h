#ifndef CSCAN_H
#define CSCAN_H
#include <stdint.h>

enum { CS_OUTRO = 0, CS_ARQUIVO = 1, CS_PASTA = 2, CS_LINK = 3 };

typedef struct {
    const char *name;   // só vale durante o callback
    uint8_t type;
    uint8_t is_mount;   // pasta que é ponto de montagem de outro volume
    uint32_t flags;     // st_flags (SF_DATALESS = só na nuvem)
    uint32_t nlink;
    uint64_t fileid;
    int64_t alloc;      // bytes ocupados no disco
    int64_t logical;
    int64_t mtime;
    int64_t atime;
} cs_entry;

typedef void (*cs_cb)(void *ctx, const cs_entry *entry);

// Lista uma pasta sem seguir links. Devolve 0 ou errno.
// O callback não pode chamar cs_list na mesma thread (o buffer é reaproveitado).
int cs_list(const char *path, cs_cb cb, void *ctx);

// Impede que a leitura baixe arquivos que só existem no iCloud/OneDrive.
int cs_no_materialize(void);

// Identificador de clone APFS (0 = sem informação).
uint64_t cs_clone_id(const char *path);

// Pasta de trabalho de um processo. Devolve 0 se conseguiu.
int cs_proc_cwd(int pid, char *out, int len);
// Memória (phys_footprint) de um processo, ou 0.
uint64_t cs_proc_footprint(int pid);
#endif
