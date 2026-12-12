/* Stronger than -decoders listing: actually allocate and open each decoder.
 * A codec can be listed but fail to initialise; open2 exercises the real path.
 */
#include <libavcodec/avcodec.h>
#include <libavutil/error.h>
#include <stdio.h>

int main(void)
{
    static const enum AVCodecID ids[] = {
        AV_CODEC_ID_H264, AV_CODEC_ID_HEVC, AV_CODEC_ID_VC1,
        AV_CODEC_ID_VVC, AV_CODEC_ID_AV1, AV_CODEC_ID_VP8, AV_CODEC_ID_VP9,
    };
    char e[AV_ERROR_MAX_STRING_SIZE];
    int fails = 0;

    for (unsigned i = 0; i < sizeof ids / sizeof *ids; i++) {
        const AVCodec *c = avcodec_find_decoder(ids[i]);
        if (!c) { printf("  %-10s FIND   FAILED\n", avcodec_get_name(ids[i])); fails++; continue; }
        AVCodecContext *ctx = avcodec_alloc_context3(c);
        if (!ctx) { printf("  %-10s ALLOC  FAILED\n", c->name); fails++; continue; }
        int rc = avcodec_open2(ctx, c, NULL);
        printf("  %-10s open=%s\n", c->name,
               rc == 0 ? "OK" : av_make_error_string(e, sizeof e, rc));
        if (rc) fails++;
        avcodec_free_context(&ctx);
    }
    printf("open failures: %d\n", fails);
    return fails ? 1 : 0;
}
