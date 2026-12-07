#include <archive.h>
#include <archive_entry.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int roundtrip(int filter, const char *name)
{
    enum { N = 65536 };

    unsigned char data[N];
    unsigned char decoded[N];

    for (size_t i = 0; i < N; i++)
        data[i] = (unsigned char)((i / 32) % 251);

    size_t capacity = 1024 * 1024;

    void *buffer = malloc(capacity);

    if (!buffer)
        return 1;

    size_t used = 0;

    struct archive *w = archive_write_new();

    if (!w)
        return 2;

    if (archive_write_set_format_pax_restricted(w)
        != ARCHIVE_OK)
        return 3;

    int rc;

    switch (filter) {

        case 1:
            rc = archive_write_add_filter_gzip(w);
            break;

        case 2:
            rc = archive_write_add_filter_bzip2(w);
            break;

        case 3:
            rc = archive_write_add_filter_lz4(w);
            break;

        case 4:
            rc = archive_write_add_filter_zstd(w);
            break;

        default:
            return 4;
    }

    if (rc != ARCHIVE_OK) {

        fprintf(stderr, "%s filter: %s\n",
                name, archive_error_string(w));

        return 5;
    }

    if (archive_write_open_memory(
        w, buffer, capacity, &used
    ) != ARCHIVE_OK)
        return 6;

    struct archive_entry *entry =
        archive_entry_new();

    if (!entry)
        return 7;

    archive_entry_set_pathname(entry, "sample.bin");
    archive_entry_set_filetype(entry, AE_IFREG);
    archive_entry_set_perm(entry, 0644);
    archive_entry_set_size(entry, N);

    if (archive_write_header(w, entry)
        != ARCHIVE_OK)
        return 8;

    if (archive_write_data(w, data, N) != N)
        return 9;

    archive_entry_free(entry);

    if (archive_write_close(w) != ARCHIVE_OK)
        return 10;

    archive_write_free(w);

    struct archive *r = archive_read_new();

    if (!r)
        return 11;

    archive_read_support_format_tar(r);
    archive_read_support_filter_all(r);

    if (archive_read_open_memory(
        r, buffer, used
    ) != ARCHIVE_OK)
        return 12;

    if (archive_read_next_header(r, &entry)
        != ARCHIVE_OK)
        return 13;

    if (strcmp(
        archive_entry_pathname(entry),
        "sample.bin"
    ))
        return 14;

    if (archive_entry_size(entry) != N)
        return 15;

    size_t total = 0;

    while (total < N) {

        la_ssize_t count = archive_read_data(
            r, decoded + total, N - total
        );

        if (count <= 0)
            return 16;

        total += (size_t)count;
    }

    if (memcmp(data, decoded, N))
        return 17;

    if (archive_read_next_header(r, &entry)
        != ARCHIVE_EOF)
        return 18;

    archive_read_free(r);

    free(buffer);

    printf("TAR + %s: %zu bytes, PASS\n",
           name, used);

    return 0;
}

int main(void)
{
    printf("Version: %s\n",
           archive_version_string());

    const char *names[] = {
        "gzip", "bzip2", "LZ4", "Zstandard"
    };

    for (int i = 0; i < 4; i++) {

        int rc = roundtrip(i + 1, names[i]);

        if (rc) {

            fprintf(stderr, "%s failed: %d\n",
                    names[i], rc);

            return rc;
        }

    }

    puts("Archive read/write round-trip: PASS");

    return 0;
}
