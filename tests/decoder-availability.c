/* Does the linked libavcodec actually provide the decoders Chromium looks up?
 * Chromium calls avcodec_find_decoder(AV_CODEC_ID_*) for the media it plays.
 * If the build disabled a decoder, that call returns NULL and playback fails.
 * Linked against two libav* sets to compare distro vs our build.
 */
#include <libavcodec/avcodec.h>
#include <libavutil/avutil.h>
#include <stdio.h>

int main(void)
{
    /* Codecs Chromium's media pipeline can request on a web page. */
    static const struct { enum AVCodecID id; const char *name; } want[] = {
        { AV_CODEC_ID_H264,        "h264"        },
        { AV_CODEC_ID_HEVC,        "hevc"        },
        { AV_CODEC_ID_VP8,         "vp8"         },
        { AV_CODEC_ID_VP9,         "vp9"         },
        { AV_CODEC_ID_AV1,         "av1"         },
        { AV_CODEC_ID_VC1,         "vc1"         },
        { AV_CODEC_ID_VVC,         "vvc"         },
        { AV_CODEC_ID_MPEG4,       "mpeg4"       },
        { AV_CODEC_ID_MPEG2VIDEO,  "mpeg2video"  },
        { AV_CODEC_ID_AAC,         "aac"         },
        { AV_CODEC_ID_MP3,         "mp3"         },
        { AV_CODEC_ID_OPUS,        "opus"        },
        { AV_CODEC_ID_VORBIS,      "vorbis"      },
    };
    const AVCodec *c;
    int missing = 0;

    printf("libavcodec %s\n", AV_STRINGIFY(LIBAVCODEC_VERSION));
    for (unsigned i = 0; i < sizeof want / sizeof *want; i++) {
        c = avcodec_find_decoder(want[i].id);
        printf("  %-12s %s%s\n", want[i].name, c ? c->name : "NOT AVAILABLE",
               c && c->capabilities & AV_CODEC_CAP_HARDWARE ? " (hw)" : "");
        if (!c) missing++;
    }
    printf("missing decoders: %d\n", missing);
    return missing ? 1 : 0;
}
