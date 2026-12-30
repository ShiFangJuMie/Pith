#include <stdlib.h>
#include <string.h>
#include <webp/decode.h>
#include <webp/encode.h>
#include <webp/mux.h>

int pith_webp_inspect(
    const uint8_t *data,
    size_t len,
    int *out_width,
    int *out_height,
    int *out_has_alpha,
    int *out_has_animation,
    int *out_format
) {
    WebPBitstreamFeatures features;
    if (WebPGetFeatures(data, len, &features) != VP8_STATUS_OK) {
        return -1;
    }
    if (out_width) *out_width = features.width;
    if (out_height) *out_height = features.height;
    if (out_has_alpha) *out_has_alpha = features.has_alpha;
    if (out_has_animation) *out_has_animation = features.has_animation;
    if (out_format) *out_format = features.format;
    return 0;
}

int pith_webp_decode_rgba(
    const uint8_t *data,
    size_t len,
    int *out_width,
    int *out_height,
    uint8_t **out_rgba
) {
    if (!data || !out_width || !out_height || !out_rgba) return -1;
    int w = 0, h = 0;
    uint8_t *rgba = WebPDecodeRGBA(data, len, &w, &h);
    if (!rgba || w <= 0 || h <= 0) {
        if (rgba) WebPFree(rgba);
        return -1;
    }
    *out_width = w;
    *out_height = h;
    *out_rgba = rgba;
    return 0;
}

int pith_webp_encode_lossless_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    int level,
    uint8_t **out_buf,
    size_t *out_len
) {
    if (!rgba || width <= 0 || height <= 0 || !out_buf || !out_len) return -1;

    WebPConfig config;
    if (!WebPConfigInit(&config)) return -1;
    if (!WebPConfigLosslessPreset(&config, level)) return -1;
    config.lossless = 1;
    // CRITICAL: Preserve exact RGB values even under alpha == 0 pixels!
    config.exact = 1;
    config.thread_level = 1;
    if (!WebPValidateConfig(&config)) return -1;

    WebPPicture pic;
    if (!WebPPictureInit(&pic)) return -1;
    pic.use_argb = 1;
    pic.width = width;
    pic.height = height;

    if (!WebPPictureImportRGBA(&pic, rgba, width * 4)) {
        WebPPictureFree(&pic);
        return -1;
    }

    WebPMemoryWriter writer;
    WebPMemoryWriterInit(&writer);
    pic.writer = WebPMemoryWrite;
    pic.custom_ptr = &writer;

    int ok = WebPEncode(&config, &pic);
    WebPPictureFree(&pic);

    if (!ok || !writer.mem || writer.size == 0) {
        WebPMemoryWriterClear(&writer);
        return -1;
    }

    *out_buf = writer.mem;
    *out_len = writer.size;
    return 0;
}

int pith_webp_encode_smart_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    float quality,
    int method,
    uint8_t **out_buf,
    size_t *out_len
) {
    if (!rgba || width <= 0 || height <= 0 || !out_buf || !out_len) return -1;

    WebPConfig config;
    if (!WebPConfigPreset(&config, WEBP_PRESET_DEFAULT, quality)) return -1;
    config.lossless = 0;
    config.method = method;
    config.use_sharp_yuv = 1;
    config.alpha_quality = 90;
    config.thread_level = 1;
    if (!WebPValidateConfig(&config)) return -1;

    WebPPicture pic;
    if (!WebPPictureInit(&pic)) return -1;
    pic.use_argb = 1;
    pic.width = width;
    pic.height = height;

    if (!WebPPictureImportRGBA(&pic, rgba, width * 4)) {
        WebPPictureFree(&pic);
        return -1;
    }

    WebPMemoryWriter writer;
    WebPMemoryWriterInit(&writer);
    pic.writer = WebPMemoryWrite;
    pic.custom_ptr = &writer;

    int ok = WebPEncode(&config, &pic);
    WebPPictureFree(&pic);

    if (!ok || !writer.mem || writer.size == 0) {
        WebPMemoryWriterClear(&writer);
        return -1;
    }

    *out_buf = writer.mem;
    *out_len = writer.size;
    return 0;
}

int pith_webp_get_chunk(
    const uint8_t *data,
    size_t len,
    const char fourcc[4],
    uint8_t **out_buf,
    size_t *out_len
) {
    if (!data || !fourcc || !out_buf || !out_len) return -1;
    *out_buf = NULL;
    *out_len = 0;

    WebPData src = { data, len };
    WebPMux *mux = WebPMuxCreate(&src, 0);
    if (!mux) return -1;

    WebPData chunk;
    WebPDataInit(&chunk);
    WebPMuxError err = WebPMuxGetChunk(mux, fourcc, &chunk);
    if (err == WEBP_MUX_OK && chunk.bytes && chunk.size > 0) {
        uint8_t *copy = (uint8_t *)WebPMalloc(chunk.size);
        if (!copy) {
            WebPMuxDelete(mux);
            return -1;
        }
        memcpy(copy, chunk.bytes, chunk.size);
        *out_buf = copy;
        *out_len = chunk.size;
        WebPMuxDelete(mux);
        return 1;
    }

    WebPMuxDelete(mux);
    return 0;
}

int pith_webp_remux(
    const uint8_t *orig_data,
    size_t orig_len,
    const uint8_t *new_image_data,
    size_t new_image_len,
    int keep_metadata,
    int strip_icc,
    const uint8_t *min_exif_data,
    size_t min_exif_len,
    uint8_t **out_buf,
    size_t *out_len
) {
    if (!orig_data || !out_buf || !out_len) return -1;
    *out_buf = NULL;
    *out_len = 0;

    WebPData src = { orig_data, orig_len };

    if (new_image_data && new_image_len > 0) {
        WebPMux *src_mux = WebPMuxCreate(&src, 0);
        if (!src_mux) return -1;

        WebPData iccp = { NULL, 0 };
        WebPData exif = { NULL, 0 };
        WebPData xmp = { NULL, 0 };

        int has_iccp = (!strip_icc && WebPMuxGetChunk(src_mux, "ICCP", &iccp) == WEBP_MUX_OK && iccp.size > 0);
        int has_exif = 0;
        if (keep_metadata) {
            has_exif = (WebPMuxGetChunk(src_mux, "EXIF", &exif) == WEBP_MUX_OK && exif.size > 0);
        } else if (min_exif_data && min_exif_len > 0) {
            exif.bytes = min_exif_data;
            exif.size = min_exif_len;
            has_exif = 1;
        }
        int has_xmp = (keep_metadata && WebPMuxGetChunk(src_mux, "XMP ", &xmp) == WEBP_MUX_OK && xmp.size > 0);

        if (!has_iccp && !has_exif && !has_xmp) {
            // No extended metadata/ICC chunks needed; raw single-chunk WebP is smallest.
            WebPMuxDelete(src_mux);
            uint8_t *copy = (uint8_t *)WebPMalloc(new_image_len);
            if (!copy) return -1;
            memcpy(copy, new_image_data, new_image_len);
            *out_buf = copy;
            *out_len = new_image_len;
            return 0;
        }

        WebPMux *dst_mux = WebPMuxNew();
        if (!dst_mux) {
            WebPMuxDelete(src_mux);
            return -1;
        }

        WebPData new_img = { new_image_data, new_image_len };
        if (WebPMuxSetImage(dst_mux, &new_img, 0) != WEBP_MUX_OK) {
            WebPMuxDelete(dst_mux);
            WebPMuxDelete(src_mux);
            return -1;
        }
        if (has_iccp && WebPMuxSetChunk(dst_mux, "ICCP", &iccp, 0) != WEBP_MUX_OK) {
            WebPMuxDelete(dst_mux);
            WebPMuxDelete(src_mux);
            return -1;
        }
        if (has_exif && WebPMuxSetChunk(dst_mux, "EXIF", &exif, 0) != WEBP_MUX_OK) {
            WebPMuxDelete(dst_mux);
            WebPMuxDelete(src_mux);
            return -1;
        }
        if (has_xmp && WebPMuxSetChunk(dst_mux, "XMP ", &xmp, 0) != WEBP_MUX_OK) {
            WebPMuxDelete(dst_mux);
            WebPMuxDelete(src_mux);
            return -1;
        }

        WebPData assembled;
        WebPDataInit(&assembled);
        WebPMuxError err = WebPMuxAssemble(dst_mux, &assembled);
        WebPMuxDelete(dst_mux);
        WebPMuxDelete(src_mux);

        if (err != WEBP_MUX_OK || !assembled.bytes || assembled.size == 0) {
            WebPDataClear(&assembled);
            return -1;
        }

        *out_buf = (uint8_t *)assembled.bytes;
        *out_len = assembled.size;
        return 0;
    } else {
        // Lossy or animated WebP: mutate container metadata only, never touch image frames!
        WebPMux *mux = WebPMuxCreate(&src, 1);
        if (!mux) return -1;

        if (strip_icc) {
            (void)WebPMuxDeleteChunk(mux, "ICCP");
        }
        if (!keep_metadata) {
            (void)WebPMuxDeleteChunk(mux, "XMP ");
            if (min_exif_data && min_exif_len > 0) {
                WebPData min_exif = { min_exif_data, min_exif_len };
                if (WebPMuxSetChunk(mux, "EXIF", &min_exif, 1) != WEBP_MUX_OK) {
                    WebPMuxDelete(mux);
                    return -1;
                }
            } else {
                (void)WebPMuxDeleteChunk(mux, "EXIF");
            }
        }

        WebPData assembled;
        WebPDataInit(&assembled);
        WebPMuxError err = WebPMuxAssemble(mux, &assembled);
        WebPMuxDelete(mux);

        if (err != WEBP_MUX_OK || !assembled.bytes || assembled.size == 0) {
            WebPDataClear(&assembled);
            return -1;
        }

        *out_buf = (uint8_t *)assembled.bytes;
        *out_len = assembled.size;
        return 0;
    }
}

void pith_webp_free(void *ptr) {
    if (ptr) {
        WebPFree(ptr);
    }
}
