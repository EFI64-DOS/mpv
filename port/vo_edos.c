/* SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-or-later */
/* Linear framebuffer video output for EFI64-DOS. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <linux/fb.h>

#include "common/msg.h"
#include "video/img_format.h"
#include "video/mp_image.h"
#include "video/out/vo.h"
#include "video/sws_utils.h"
#include "sub/osd.h"

struct priv {
    int fd, width, height, line_length, x, y, fmt;
    size_t bytes;
    uint8_t *pixels, *saved;
    struct mp_sws_context *sws;
    struct mp_image *frame;
};

static int preinit(struct vo *vo)
{
    struct priv *p = vo->priv;
    p->fd = open("/dev/fb0", O_RDWR);
    if (p->fd < 0) {
        MP_ERR(vo, "open /dev/fb0: %s\n", strerror(errno));
        return -1;
    }
    struct fb_var_screeninfo var;
    struct fb_fix_screeninfo fix;
    if (ioctl(p->fd, FBIOGET_VSCREENINFO, &var) < 0 ||
        ioctl(p->fd, FBIOGET_FSCREENINFO, &fix) < 0 ||
        var.bits_per_pixel != 32 || var.xres == 0 || var.yres == 0 ||
        fix.line_length < var.xres * 4 ||
        (var.red.offset != 16 && var.red.offset != 0) ||
        var.green.offset != 8 ||
        var.blue.offset != (var.red.offset == 16 ? 0 : 16)) {
        MP_ERR(vo, "Unsupported EFI64-DOS framebuffer format\n");
        close(p->fd);
        p->fd = -1;
        return -1;
    }
    p->width = var.xres;
    p->height = var.yres;
    p->line_length = fix.line_length;
    p->bytes = (size_t)fix.line_length * var.yres;
    // The fourth framebuffer byte has no alpha channel.  Advertise an
    // opaque RGB format so libass's software blender need not unpremultiply.
    p->fmt = var.red.offset == 16 ? IMGFMT_BGR0 : IMGFMT_RGB0;
    p->pixels = mmap(NULL, p->bytes, PROT_READ | PROT_WRITE, MAP_SHARED, p->fd, 0);
    if (p->pixels == MAP_FAILED)
        p->pixels = NULL; // Regular /dev/fb0 writes remain available.
    p->saved = malloc(p->bytes);
    if (p->saved) {
        if (p->pixels) {
            memcpy(p->saved, p->pixels, p->bytes);
        } else if (lseek(p->fd, 0, SEEK_SET) < 0 ||
                   read(p->fd, p->saved, p->bytes) != (ssize_t)p->bytes) {
            free(p->saved);
            p->saved = NULL;
        }
    }
    p->sws = mp_sws_alloc(vo);
    p->sws->log = vo->log;
    mp_sws_enable_cmdline_opts(p->sws, vo->global);
    return 0;
}

static int query_format(struct vo *vo, int format)
{
    struct priv *p = vo->priv;
    return p->sws && mp_sws_supported_format(format);
}

static int reconfig(struct vo *vo, struct mp_image_params *params)
{
    struct priv *p = vo->priv;
    if (params->w <= 0 || params->h <= 0) return -1;
    vo->dwidth = p->width;
    vo->dheight = p->height;
    double aspect = (double)params->w * (params->p_w > 0 ? params->p_w : 1) /
                    ((double)params->h * (params->p_h > 0 ? params->p_h : 1));
    int width = p->width;
    int height = (int)(width / aspect + 0.5);
    if (height > p->height) {
        height = p->height;
        width = (int)(height * aspect + 0.5);
    }
    if (width < 1 || height < 1) return -1;
    p->x = (p->width - width) / 2;
    p->y = (p->height - height) / 2;
    if (p->frame) talloc_free(p->frame);
    p->frame = mp_image_alloc(p->fmt, width, height);
    if (!p->frame) return -1;
    p->sws->src = *params;
    p->sws->dst = (struct mp_image_params) {
        .imgfmt = p->fmt, .w = width, .h = height, .p_w = 1, .p_h = 1,
    };
    if (mp_sws_reinit(p->sws) < 0) return -1;
    if (p->pixels) memset(p->pixels, 0, p->bytes);
    return 0;
}

static bool draw_frame(struct vo *vo, struct vo_frame *frame)
{
    struct priv *p = vo->priv;
    if (frame->current && p->frame) {
        if (mp_sws_scale(p->sws, p->frame, frame->current) < 0)
            return false;
        struct mp_osd_res osd = {
            .w = p->frame->w, .h = p->frame->h, .display_par = 1,
        };
        osd_draw_on_image(vo->osd, osd, frame->current->pts, 0, p->frame);
    }
    return VO_TRUE;
}

static void flip_page(struct vo *vo)
{
    struct priv *p = vo->priv;
    if (!p->frame) return;
    size_t row_bytes = (size_t)p->frame->w * 4;
    for (int y = 0; y < p->frame->h; ++y) {
        const uint8_t *src = p->frame->planes[0] + (ptrdiff_t)y * p->frame->stride[0];
        size_t offset = (size_t)(p->y + y) * p->line_length + (size_t)p->x * 4;
        if (p->pixels) {
            memcpy(p->pixels + offset, src, row_bytes);
        } else if (lseek(p->fd, offset, SEEK_SET) >= 0) {
            (void)write(p->fd, src, row_bytes);
        }
    }
}

static int control(struct vo *vo, uint32_t request, void *data)
{
    return VO_NOTIMPL;
}

static void uninit(struct vo *vo)
{
    struct priv *p = vo->priv;
    if (p->frame) talloc_free(p->frame);
    if (p->saved) {
        if (p->pixels) {
            memcpy(p->pixels, p->saved, p->bytes);
        } else if (lseek(p->fd, 0, SEEK_SET) >= 0) {
            (void)write(p->fd, p->saved, p->bytes);
        }
        free(p->saved);
    }
    if (p->pixels) munmap(p->pixels, p->bytes);
    if (p->fd >= 0) close(p->fd);
}

const struct vo_driver video_out_edos = {
    .description = "EFI64-DOS framebuffer",
    .name = "edos",
    .priv_size = sizeof(struct priv),
    .preinit = preinit,
    .query_format = query_format,
    .reconfig = reconfig,
    .draw_frame = draw_frame,
    .flip_page = flip_page,
    .control = control,
    .uninit = uninit,
};
