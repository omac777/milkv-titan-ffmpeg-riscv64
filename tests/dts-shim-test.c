/* Differential test for the av_stream_get_first_dts shim.
 * The distro ffmpeg-free is the SAME upstream tag (n9.0.2) and exports the
 * symbol natively, so its return value is the reference implementation.
 * Print one line per stream; the harness diffs distro vs our build.
 */
#include <libavformat/avformat.h>
#include <libavutil/error.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    AVFormatContext *fmt = NULL;
    int ret;

    if (argc < 2) { fprintf(stderr, "usage: %s file\n", argv[0]); return 2; }

    ret = avformat_open_input(&fmt, argv[1], NULL, NULL);
    if (ret < 0) {
        char e[AV_ERROR_MAX_STRING_SIZE];
        fprintf(stderr, "open_input failed: %s\n", av_make_error_string(e, sizeof e, ret));
        return 1;
    }
    /* Value before find_stream_info: upstream keeps first_dts at AV_NOPTS_VALUE
     * until the timestamp-generation state is initialised during probing. */
    for (unsigned i = 0; i < fmt->nb_streams; i++)
        printf("pre  %u %lld\n", i, (long long)av_stream_get_first_dts(fmt->streams[i]));

    ret = avformat_find_stream_info(fmt, NULL);
    if (ret < 0) {
        char e[AV_ERROR_MAX_STRING_SIZE];
        fprintf(stderr, "find_stream_info failed: %s\n", av_make_error_string(e, sizeof e, ret));
        avformat_close_input(&fmt);
        return 1;
    }
    for (unsigned i = 0; i < fmt->nb_streams; i++) {
        AVStream *st = fmt->streams[i];
        printf("post %u %lld tb=%lld/%d st=%d\n", i,
               (long long)av_stream_get_first_dts(st),
               (long long)st->time_base.num, st->time_base.den, st->start_time != 0);
    }
    avformat_close_input(&fmt);
    return 0;
}
