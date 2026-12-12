/* Enumerate VA-API decode capability of the local GPU.
 * Read-only: opens /dev/dri/renderD128, queries profiles/entrypoints, exits.
 */
#include <va/va.h>
#include <va/va_drm.h>
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>

int main(void)
{
    int fd = open("/dev/dri/renderD128", O_RDWR);
    if (fd < 0) { perror("open /dev/dri/renderD128"); return 2; }

    VADisplay d = vaGetDisplayDRM(fd);
    if (!d) { fprintf(stderr, "vaGetDisplayDRM failed\n"); return 1; }

    int M = 1, m = 0;
    if (vaInitialize(d, &M, &m)) { fprintf(stderr, "vaInitialize failed\n"); return 1; }
    printf("VA-API %d.%d  driver_hint=%s\n", M, m,
           getenv("LIBVA_DRIVER_NAME") ? getenv("LIBVA_DRIVER_NAME") : "auto");

    VAProfile p[40];
    int n = 40;
    int rc = vaQueryConfigProfiles(d, p, &n);
    if (rc != VA_STATUS_SUCCESS) { fprintf(stderr, "vaQueryConfigProfiles rc=%d\n", rc); return 1; }

    printf("profiles=%d   (VAEntrypointVLD=%d means decode)\n", n, (int)VAEntrypointVLD);
    int decodes = 0;
    for (int i = 0; i < n; i++) {
        VAEntrypoint ep[16];
        int k = 16;
        if (vaQueryConfigEntrypoints(d, p[i], ep, &k) != VA_STATUS_SUCCESS) continue;
        for (int j = 0; j < k; j++) {
            int is_vld = (ep[j] == VAEntrypointVLD);
            printf("  profile=%-3d entry=%-3d %s\n", (int)p[i], (int)ep[j],
                   is_vld ? "DECODE" : "encode/other");
            if (is_vld) decodes++;
        }
    }
    printf("decode-capable profile/entrypoint combos: %d\n", decodes);
    vaTerminate(d);
    return 0;
}
