#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <openssl/evp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

/* Build host only. GNU objcopy owns all ELF parsing and layout updates. */
static char *work;
static char gains_path[4096], note_path[4096], image_path[4096];
static void cleanup(void)
{
    if (!work) return;
    if (*image_path) unlink(image_path);
    if (*gains_path) unlink(gains_path);
    if (*note_path) unlink(note_path);
    rmdir(work);
}
static void fail(const char *reason)
{
    fprintf(stderr, "publish-gains: %s\n", reason);
    exit(EXIT_FAILURE);
}
static void output_file(const char *path, const void *buf, size_t n)
{
    FILE *f = fopen(path, "wb");
    if (!f || fwrite(buf, 1, n, f) != n || fclose(f)) fail(path);
}
static void name_in_work(char *out, size_t capacity, const char *name)
{
    if (snprintf(out, capacity, "%s/%s", work, name) >= (int)capacity) fail("path too long");
}
int main(int argc, char **argv)
{
    const bool refresh = argc == 7 && !strcmp(argv[6], "--if-linked");
    if (argc != 6 && !refresh) fail("usage: publish-gains OBJCOPY TEMPLATE GNU-NOTE GAINS OUTPUT [--if-linked]");
    static_assert(sizeof(float) == 4 && __STDC_IEC_559__, "IEEE 754 binary32 required");
    const uint16_t endian = 1;
    if (*(const uint8_t *)&endian != 1) fail("expected a little-endian native host");
    FILE *f = fopen(argv[4], "r");
    float gains[8];
    char key[8];
    for (int row = 0; row < 2; ++row) {
        if (!f || fscanf(f, "%7s", key) != 1 || strcmp(key, row ? "kd" : "kp")) fail("expected kp and kd rows");
        for (int col = 0; col < 4; ++col) {
            float *value = &gains[4 * row + col];
            if (fscanf(f, "%f", value) != 1 || !isfinite(*value)) fail("expected four finite gains per row");
        }
    }
    if (fscanf(f, "%7s", key) != EOF || ferror(f) || fclose(f)) fail("unexpected parameter data");
    // On a clean build the link step publishes the initial image.
    if (refresh && access(argv[2], F_OK) != 0 && errno == ENOENT) return 0;
    unsigned char note[36], material[sizeof note + sizeof gains];
    Elf32_Nhdr hdr;
    f = fopen(argv[3], "rb");
    if (!f || fread(note, 1, sizeof note, f) != sizeof note || fgetc(f) != EOF || ferror(f) || fclose(f)) fail("invalid template build ID size");
    memcpy(&hdr, note, sizeof hdr);
    if (hdr.n_namesz != 4 || hdr.n_descsz != 20 || hdr.n_type != NT_GNU_BUILD_ID || memcmp(note+sizeof hdr,"GNU",4)) fail("expected a GNU SHA-1 build ID");
    memcpy(material, note, sizeof note);
    memcpy(material + sizeof note, gains, sizeof gains);
    unsigned int length = 0;
    if (!EVP_Digest(material, sizeof material, note + 16, &length, EVP_sha1(), NULL) || length != 20) fail("cannot derive the output build ID");
    char *dir = NULL;
    if (asprintf(&dir, "%s.tmp.XXXXXX", argv[5]) < 0 || !mkdtemp(dir)) fail("cannot create a temporary output directory");
    work = dir;
    atexit(cleanup);
    name_in_work(gains_path, sizeof gains_path, "gains");
    name_in_work(note_path, sizeof note_path, "note");
    name_in_work(image_path, sizeof image_path, "image");
    output_file(gains_path, gains, sizeof gains);
    output_file(note_path, note, sizeof note);
    char *section, *id;
    if (asprintf(&section, ".s10_policy_gains=%s", gains_path) < 0 || asprintf(&id, ".note.gnu.build-id=%s", note_path) < 0) fail("out of memory");
    pid_t pid = fork();
    if (pid == 0) {
        execl(argv[1], argv[1], "--update-section", section, "--update-section", id, argv[2], image_path, (char *)NULL);
        _exit(127);
    }
    int status;
    if (pid < 0) fail("cannot start objcopy");
    while (waitpid(pid, &status, 0) < 0) if (errno != EINTR) fail("waiting for objcopy failed");
    if (!WIFEXITED(status) || WEXITSTATUS(status)) fail("objcopy failed");
    if (rename(image_path, argv[5])) fail("cannot publish executable");
    return 0;
}
