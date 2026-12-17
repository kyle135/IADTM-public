// =============================================================================
// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
//
// File: bmp_scaler.c
//
// Purpose:
//   Combined BMP image scaler supporting independent horizontal and vertical
//   scaling in both up (1–8×) and down (2×+) directions.
//
//   This file consolidates and corrects the four original single-purpose
//   scalers (horizontal up/down, vertical up/down) into one program, sharing
//   the single 3-tap FIR filter kernel and scale-chart state machine.
//
// Algorithm Overview:
//   Processing is organised as a two-stage pipeline for each input row:
//
//   Stage 1 – Horizontal scaling (per row, buffered):
//     UP:   For each input pixel, its left/right neighbours are clamped to the
//           image boundary and the GEN_PXL state machine (identical to the
//           vertical up-scaler) produces 'h_scale' output pixels.
//     DOWN: For every h_scale-th input column a 3-tap filter centred on that
//           column is written as one output pixel (mirroring the vertical
//           down-scaler algorithm across columns).
//
//   Stage 2 – Vertical scaling (three-row pipeline):
//     UP:   The same GEN_PXL state machine is applied across the three
//           horizontally-scaled line buffers (X, Y, Z) to emit 'v_scale'
//           interpolated output rows per input row consumed.
//     DOWN: A 3-tap filter across the three line buffers is written as one
//           output row whenever the current row index matches the next
//           scheduled output position.
//
// Supported Scale Factors:
//   Up:   1× – 8× (per axis)
//   Down: 2× – any integer (per axis)
//
// Usage:
//   bmp_scaler <input.bmp> <h_scale> <v_scale>
//
//   h_scale / v_scale:
//     > 0  upscale by that factor   (e.g.  2 = double the dimension)
//     < 0  downscale by |factor|    (e.g. -2 = halve the dimension)
//      ±1  passthrough (no change)
//
//   Examples:
//     bmp_scaler photo.bmp  2  2   → 2× horizontal AND vertical upscale
//     bmp_scaler photo.bmp -3  1   → 3× horizontal downscale, height unchanged
//     bmp_scaler photo.bmp  4 -2   → 4× horizontal upscale, 2× vertical downscale
//
// Build:
//   gcc -Wall -Wextra -o bmp_scaler bmp_scaler.c
//
// Known Limitations:
//   - Maximum input/output dimensions: 3000 × 3000 pixels.
//   - Upscale factors > 8 are not supported (state machine is 8-entry).
//   - Only uncompressed 24 bpp or 32 bpp (alpha ignored) BMP files are handled.
//   - Integer downscale: output width/height = floor(input / |factor|).
// =============================================================================

#include <stdio.h>
#include <string.h>
#include <stdlib.h>

// -----------------------------------------------------------------------------
// Dimension limits
// These govern the size of the static line-memory arrays.  Each array occupies
// MAX_SCREEN_WIDTH × COLOR_CHANNELS × sizeof(unsigned int) bytes.
// -----------------------------------------------------------------------------
#define MAX_SCREEN_WIDTH  (3000)
#define MAX_SCREEN_HEIGHT (3000)

// -----------------------------------------------------------------------------
// Colour channel indices
// -----------------------------------------------------------------------------
#define COLOR_CHANNELS  (3)
#define RED_CHANNEL     (0)
#define GREEN_CHANNEL   (1)
#define BLUE_CHANNEL    (2)

// -----------------------------------------------------------------------------
// 3-tap symmetric FIR filter
//
//   output = (C1*P1 + C2*P2 + C3*P3) / GAIN
//
// Default: equal-weight (box) filter.
// For a triangular (tent) filter set C1=1, C2=2, C3=1 (GAIN=4).
// -----------------------------------------------------------------------------
#define C1   (1)
#define C2   (1)
#define C3   (1)
#define GAIN (C1 + C2 + C3)
#define FILTER_PIXEL(P1, P2, P3) \
    (((C1 * (P1)) + (C2 * (P2)) + (C3 * (P3))) / (GAIN))

// -----------------------------------------------------------------------------
// Up-scaling state identifiers used in UP_SCALE_CHART.
//
// Each GEN_PXL_n value selects one of eight possible interpolated positions
// between the "previous" (X), "current" (Y), and "next" (Z) input lines or
// pixels.  DONE terminates the state sequence for a given scale factor.
//
// Position map (for an equal-weight 3-tap filter with F = FILTER(X, Y, Z)):
//   GEN_PXL_1  FILTER(X, F, Y)     — biased toward X
//   GEN_PXL_2  FILTER(X, Y, Z)     — symmetric blend
//   GEN_PXL_3  FILTER(F, Y, Z)     — biased toward Y (approaching from X side)
//   GEN_PXL_4  Y                   — exact copy of current input
//   GEN_PXL_5  FILTER(Y, F, Z)     — biased toward Y (approaching from Z side)
//   GEN_PXL_6  FILTER(X, Y, Z)     — symmetric blend (post Y, toward Z)
//   GEN_PXL_7  FILTER(Y, F, Z)     — biased toward Z
//   GEN_PXL_8  Z                   — exact copy of next input
// -----------------------------------------------------------------------------
#define GEN_PXL_1 (1)
#define GEN_PXL_2 (2)
#define GEN_PXL_3 (3)
#define GEN_PXL_4 (4)
#define GEN_PXL_5 (5)
#define GEN_PXL_6 (6)
#define GEN_PXL_7 (7)
#define GEN_PXL_8 (8)
#define DONE      (9)

// -----------------------------------------------------------------------------
// Up-scaling state chart (shared for both horizontal and vertical up-scaling)
//
// UP_SCALE_CHART[N-1] lists the GEN_PXL states to execute for scale factor N.
// Each row is DONE-terminated.  The number of non-DONE entries equals N.
// -----------------------------------------------------------------------------
static const unsigned int UP_SCALE_CHART[8][9] = {
    /* 1× */ { GEN_PXL_4, DONE,      DONE,      DONE,      DONE,      DONE,      DONE,      DONE,      DONE },
    /* 2× */ { GEN_PXL_2, GEN_PXL_4, DONE,      DONE,      DONE,      DONE,      DONE,      DONE,      DONE },
    /* 3× */ { GEN_PXL_2, GEN_PXL_4, GEN_PXL_6, DONE,      DONE,      DONE,      DONE,      DONE,      DONE },
    /* 4× */ { GEN_PXL_2, GEN_PXL_3, GEN_PXL_4, GEN_PXL_6, DONE,      DONE,      DONE,      DONE,      DONE },
    /* 5× */ { GEN_PXL_2, GEN_PXL_3, GEN_PXL_4, GEN_PXL_5, GEN_PXL_6, DONE,      DONE,      DONE,      DONE },
    /* 6× */ { GEN_PXL_1, GEN_PXL_2, GEN_PXL_3, GEN_PXL_4, GEN_PXL_5, GEN_PXL_6, DONE,      DONE,      DONE },
    /* 7× */ { GEN_PXL_1, GEN_PXL_2, GEN_PXL_3, GEN_PXL_4, GEN_PXL_5, GEN_PXL_6, GEN_PXL_7, DONE,      DONE },
    /* 8× */ { GEN_PXL_1, GEN_PXL_2, GEN_PXL_3, GEN_PXL_4, GEN_PXL_5, GEN_PXL_6, GEN_PXL_7, GEN_PXL_8, DONE }
};

// =============================================================================
// Internal helpers
// =============================================================================

// -----------------------------------------------------------------------------
// copy_row – copy src[0..width-1][COLOR_CHANNELS] into dst.
// -----------------------------------------------------------------------------
static void copy_row(
    unsigned int       dst[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    const unsigned int src[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int       width)
{
    unsigned int col, ch;
    for (col = 0; col < width; col++)
        for (ch = 0; ch < COLOR_CHANNELS; ch++)
            dst[col][ch] = src[col][ch];
}

// -----------------------------------------------------------------------------
// read_bmp_row – read one BGR(A) row from the file into row_buf.
//
// Pixels are stored as [col][channel] with channel indices:
//   BLUE_CHANNEL=0, GREEN_CHANNEL=1, RED_CHANNEL=2.
// The alpha byte (if bits_per_pixel == 32) is read and discarded.
// -----------------------------------------------------------------------------
static void read_bmp_row(
    FILE              *fp,
    unsigned int       row_buf[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int       width,
    unsigned short     bits_per_pixel)
{
    unsigned char dummy;
    unsigned int  col;
    unsigned int  bytes_per_pixel = (bits_per_pixel == 32) ? 4u : 3u;
    unsigned int  row_bytes       = width * bytes_per_pixel;
    unsigned int  row_stride      = (row_bytes + 3u) & ~3u;
    unsigned int  padding         = row_stride - row_bytes;

    for (col = 0; col < width; col++) {
        fread(&row_buf[col][BLUE_CHANNEL],  sizeof(unsigned char), 1, fp);
        fread(&row_buf[col][GREEN_CHANNEL], sizeof(unsigned char), 1, fp);
        fread(&row_buf[col][RED_CHANNEL],   sizeof(unsigned char), 1, fp);
        if (bits_per_pixel == 32)
            fread(&dummy, sizeof(unsigned char), 1, fp);
    }
    /* Consume row padding to keep the file pointer aligned. */
    while (padding--)
        fread(&dummy, sizeof(unsigned char), 1, fp);
}

// -----------------------------------------------------------------------------
// write_filtered_row – write FILTER(rx, ry, rz) per pixel to the output file.
// Used for vertical down-scaling to produce one output row from three buffers.
// -----------------------------------------------------------------------------
static void write_filtered_row(
    FILE         *fp,
    unsigned int  rx[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int  ry[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int  rz[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int  width)
{
    unsigned int col, ch;
    unsigned int padding = ((width * 3u + 3u) & ~3u) - width * 3u;
    for (col = 0; col < width; col++)
        for (ch = 0; ch < COLOR_CHANNELS; ch++)
            fputc((unsigned char)FILTER_PIXEL(rx[col][ch], ry[col][ch], rz[col][ch]), fp);
    while (padding--)
        fputc(0, fp);
}

// =============================================================================
// Horizontal scaling
// =============================================================================

// -----------------------------------------------------------------------------
// h_scale_up_row – horizontal up-scaling by 'scale' (1–8).
//
// For each input pixel i the function clamps its left/right neighbours to the
// image boundary (mirror padding) then runs the GEN_PXL state machine to
// produce 'scale' output pixels, storing them in out_buf[i*scale .. i*scale+scale-1].
//
// *out_width is set to in_width * scale.
// -----------------------------------------------------------------------------
static void h_scale_up_row(
    unsigned int  in_buf[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int  in_width,
    unsigned int  scale,
    unsigned int  out_buf[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int *out_width)
{
    unsigned int i, ch, s;
    *out_width = in_width * scale;

    for (i = 0; i < in_width; i++) {
        /* Clamped neighbours for boundary mirroring */
        unsigned int left  = (i == 0)            ? 0            : i - 1;
        unsigned int right = (i == in_width - 1) ? in_width - 1 : i + 1;

        unsigned int px[COLOR_CHANNELS]; /* previous (left)  pixel */
        unsigned int py[COLOR_CHANNELS]; /* current           pixel */
        unsigned int pz[COLOR_CHANNELS]; /* next    (right)  pixel */
        unsigned int pf[COLOR_CHANNELS]; /* pre-computed 3-tap filtered centre */

        for (ch = 0; ch < COLOR_CHANNELS; ch++) {
            px[ch] = in_buf[left][ch];
            py[ch] = in_buf[i][ch];
            pz[ch] = in_buf[right][ch];
            pf[ch] = FILTER_PIXEL(px[ch], py[ch], pz[ch]);
        }

        /* Emit 'scale' output pixels using the shared state machine */
        unsigned int out_pos = i * scale;
        for (s = 0; UP_SCALE_CHART[scale - 1][s] != DONE; s++, out_pos++) {
            unsigned int state = UP_SCALE_CHART[scale - 1][s];
            for (ch = 0; ch < COLOR_CHANNELS; ch++) {
                unsigned int v;
                switch (state) {
                    case GEN_PXL_1: v = FILTER_PIXEL(px[ch], pf[ch], py[ch]); break;
                    case GEN_PXL_2: v = FILTER_PIXEL(px[ch], py[ch], pz[ch]); break;
                    case GEN_PXL_3: v = FILTER_PIXEL(pf[ch], py[ch], pz[ch]); break;
                    case GEN_PXL_4: v = py[ch];                                break;
                    case GEN_PXL_5: v = FILTER_PIXEL(py[ch], pf[ch], pz[ch]); break;
                    case GEN_PXL_6: v = FILTER_PIXEL(px[ch], py[ch], pz[ch]); break;
                    case GEN_PXL_7: v = FILTER_PIXEL(py[ch], pf[ch], pz[ch]); break;
                    case GEN_PXL_8: v = pz[ch];                                break;
                    default:        v = py[ch];                                break;
                }
                out_buf[out_pos][ch] = v;
            }
        }
    }
}

// -----------------------------------------------------------------------------
// h_scale_down_row – horizontal down-scaling by 'scale' (2+).
//
// For each output column k the function samples the input at position
//   center = k * scale + (scale - 1)
// and applies a 3-tap filter using the adjacent input columns, clamped to the
// image boundary.  This mirrors the vertical down-scaler's row-selection logic
// applied across columns instead of rows.
//
// *out_width is set to floor(in_width / scale).
// -----------------------------------------------------------------------------
static void h_scale_down_row(
    unsigned int  in_buf[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int  in_width,
    unsigned int  scale,
    unsigned int  out_buf[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int *out_width)
{
    unsigned int out_col, ch;
    *out_width = in_width / scale;

    for (out_col = 0; out_col < *out_width; out_col++) {
        /* Centre of the filter window (same positions as vertical down-scaler) */
        unsigned int center = out_col * scale + (scale - 1);
        unsigned int prev   = (center > 0)              ? center - 1 : 0;
        unsigned int next   = (center + 1 < in_width)   ? center + 1 : in_width - 1;

        for (ch = 0; ch < COLOR_CHANNELS; ch++) {
            out_buf[out_col][ch] = FILTER_PIXEL(
                in_buf[prev][ch],
                in_buf[center][ch],
                in_buf[next][ch]);
        }
    }
}

// =============================================================================
// Vertical up-scaling
// =============================================================================

// -----------------------------------------------------------------------------
// v_up_emit_rows – emit 'v_scale' vertically interpolated output rows.
//
// The function uses the GEN_PXL state machine on the three horizontally-scaled
// line buffers (X = previous-previous row, Y = previous row, Z = current row).
//
// After all output rows have been written the pipeline is advanced:
//   X ← Y,  Y ← Z
// so that the caller can immediately load a new row into Z for the next call.
//
// @param line_x    Line buffer: row N-1 (previous-previous).
// @param line_y    Line buffer: row N   (previous).
// @param line_z    Line buffer: row N+1 (current / next input).
// @param width     Number of pixels per (horizontally-scaled) row.
// @param v_scale   Integer vertical up-scale factor (1–8).
// @param fp        Output file handle.
// -----------------------------------------------------------------------------
static void v_up_emit_rows(
    unsigned int line_x[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int line_y[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int line_z[MAX_SCREEN_WIDTH][COLOR_CHANNELS],
    unsigned int width,
    unsigned int v_scale,
    FILE        *fp)
{
    unsigned int i, ch, s;

    /* Pre-compute the 3-tap filtered centre line: FILTER(X, Y, Z) per pixel. */
    static unsigned int filt[MAX_SCREEN_WIDTH][COLOR_CHANNELS];
    for (i = 0; i < width; i++)
        for (ch = 0; ch < COLOR_CHANNELS; ch++)
            filt[i][ch] = FILTER_PIXEL(line_x[i][ch], line_y[i][ch], line_z[i][ch]);

    /* Walk the state machine: one outer iteration = one output row. */
    unsigned int padding = ((width * 3u + 3u) & ~3u) - width * 3u;
    for (s = 0; UP_SCALE_CHART[v_scale - 1][s] != DONE; s++) {
        unsigned int state = UP_SCALE_CHART[v_scale - 1][s];
        unsigned int pad;

        for (i = 0; i < width; i++) {
            for (ch = 0; ch < COLOR_CHANNELS; ch++) {
                unsigned int v;
                switch (state) {
                    case GEN_PXL_1: v = FILTER_PIXEL(line_x[i][ch], filt[i][ch], line_y[i][ch]); break;
                    case GEN_PXL_2: v = FILTER_PIXEL(line_x[i][ch], line_y[i][ch], line_z[i][ch]); break;
                    case GEN_PXL_3: v = FILTER_PIXEL(filt[i][ch], line_y[i][ch], line_z[i][ch]); break;
                    case GEN_PXL_4: v = line_y[i][ch]; break;
                    case GEN_PXL_5: v = FILTER_PIXEL(line_y[i][ch], filt[i][ch], line_z[i][ch]); break;
                    case GEN_PXL_6: v = FILTER_PIXEL(line_x[i][ch], line_y[i][ch], line_z[i][ch]); break;
                    case GEN_PXL_7: v = FILTER_PIXEL(line_y[i][ch], filt[i][ch], line_z[i][ch]); break;
                    case GEN_PXL_8: v = line_z[i][ch]; break;
                    default:        v = line_y[i][ch]; break;
                }
                fputc((unsigned char)v, fp);
            }
        }
        /* Emit row padding to maintain 4-byte row alignment. */
        for (pad = 0; pad < padding; pad++)
            fputc(0, fp);

        /* Advance the pipeline once all output rows for this input row are done. */
        if (UP_SCALE_CHART[v_scale - 1][s + 1] == DONE) {
            for (i = 0; i < width; i++)
                for (ch = 0; ch < COLOR_CHANNELS; ch++) {
                    line_x[i][ch] = line_y[i][ch];
                    line_y[i][ch] = line_z[i][ch];
                }
        }
    }
}

// =============================================================================
// BMP header writer
// =============================================================================

// -----------------------------------------------------------------------------
// write_bmp_header – write a standard 54-byte BMP header for a 24 bpp image.
// -----------------------------------------------------------------------------
static void write_bmp_header(
    FILE        *fp,
    unsigned int img_width,
    unsigned int img_height,
    unsigned int hresolution,
    unsigned int vresolution)
{
    /* BMP rows must be padded to a 4-byte boundary. */
    unsigned int   row_stride    = (img_width * 3u + 3u) & ~3u;

    /* BITMAPFILEHEADER (14 bytes) */
    unsigned char  magic[2]      = { 'B', 'M' };
    unsigned int   file_size     = 54u + row_stride * img_height;
    unsigned short reserved1     = 0;
    unsigned short reserved2     = 0;
    unsigned int   pixel_offset  = 54;

    /* BITMAPINFOHEADER (40 bytes) */
    unsigned int   info_size     = 40;
    unsigned int   width         = img_width;
    unsigned int   height        = img_height;
    unsigned short planes        = 1;
    unsigned short bpp           = 24;
    unsigned int   compression   = 0;
    unsigned int   image_size    = row_stride * img_height;
    unsigned int   xres          = hresolution;
    unsigned int   yres          = vresolution;
    unsigned int   clr_used      = 0;
    unsigned int   clr_important = 0;

    printf("--- Output BMP Header ---\n");
    printf("  magic:           %c%c\n",  magic[0], magic[1]);
    printf("  file_size:       %u\n",    file_size);
    printf("  pixel_offset:    %u\n",    pixel_offset);
    printf("  width:           %u\n",    width);
    printf("  height:          %u\n",    height);
    printf("  bits_per_pixel:  %u\n",    bpp);
    printf("  image_size:      %u\n",    image_size);

    fwrite(magic,          sizeof(unsigned char), 2, fp);
    fwrite(&file_size,     sizeof(unsigned char), 4, fp);
    fwrite(&reserved1,     sizeof(unsigned char), 2, fp);
    fwrite(&reserved2,     sizeof(unsigned char), 2, fp);
    fwrite(&pixel_offset,  sizeof(unsigned char), 4, fp);
    fwrite(&info_size,     sizeof(unsigned char), 4, fp);
    fwrite(&width,         sizeof(unsigned char), 4, fp);
    fwrite(&height,        sizeof(unsigned char), 4, fp);
    fwrite(&planes,        sizeof(unsigned char), 2, fp);
    fwrite(&bpp,           sizeof(unsigned char), 2, fp);
    fwrite(&compression,   sizeof(unsigned char), 4, fp);
    fwrite(&image_size,    sizeof(unsigned char), 4, fp);
    fwrite(&xres,          sizeof(unsigned char), 4, fp);
    fwrite(&yres,          sizeof(unsigned char), 4, fp);
    fwrite(&clr_used,      sizeof(unsigned char), 4, fp);
    fwrite(&clr_important, sizeof(unsigned char), 4, fp);
}

// =============================================================================
// main
// =============================================================================
int main(int argc, char *argv[])
{
    // -------------------------------------------------------------------------
    // Argument parsing
    // -------------------------------------------------------------------------
    if (argc != 4) {
        printf("Usage: %s <input.bmp> <h_scale> <v_scale>\n\n", argv[0]);
        printf("  h_scale / v_scale:\n");
        printf("    > 0  upscale   that axis by the factor (1–8)\n");
        printf("    < 0  downscale that axis by |factor|   (2 or more)\n");
        printf("     1   passthrough (width/height unchanged)\n\n");
        printf("  Examples:\n");
        printf("    %s photo.bmp  2  2   2× upscale both axes\n", argv[0]);
        printf("    %s photo.bmp -3  1   3× horizontal downscale only\n", argv[0]);
        printf("    %s photo.bmp  4 -2   4× H upscale + 2× V downscale\n", argv[0]);
        return 1;
    }

    int h_scale_arg = atoi(argv[2]);
    int v_scale_arg = atoi(argv[3]);

    if (h_scale_arg == 0 || v_scale_arg == 0) {
        fprintf(stderr, "Error: scale factors cannot be 0.\n");
        return 1;
    }
    if (h_scale_arg > 8) {
        fprintf(stderr, "Error: horizontal upscale factor %d exceeds maximum of 8.\n", h_scale_arg);
        return 1;
    }
    if (v_scale_arg > 8) {
        fprintf(stderr, "Error: vertical upscale factor %d exceeds maximum of 8.\n", v_scale_arg);
        return 1;
    }
    if (h_scale_arg < -1 && -h_scale_arg > (int)MAX_SCREEN_WIDTH) {
        fprintf(stderr, "Error: horizontal downscale factor too large.\n");
        return 1;
    }

    unsigned int h_factor = (unsigned int)(h_scale_arg > 0 ?  h_scale_arg : -h_scale_arg);
    unsigned int v_factor = (unsigned int)(v_scale_arg > 0 ?  v_scale_arg : -v_scale_arg);
    int h_up = (h_scale_arg > 0);  /* 1 = upscale, 0 = downscale */
    int v_up = (v_scale_arg > 0);

    // -------------------------------------------------------------------------
    // Build file names
    // -------------------------------------------------------------------------
    char input_filename[150];
    char output_filename[150];
    char suffix[64];

    strncpy(input_filename, argv[1], sizeof(input_filename) - 1);
    input_filename[sizeof(input_filename) - 1] = '\0';

    size_t in_len = strlen(input_filename);
    if (in_len < 5) {
        fprintf(stderr, "Error: input filename '%s' is too short.\n", input_filename);
        return 1;
    }

    /* Strip ".bmp" suffix, then append the scale description. */
    strncpy(output_filename, input_filename, in_len - 4);
    output_filename[in_len - 4] = '\0';

    snprintf(suffix, sizeof(suffix), "_%s%dX_h_%s%dX_v.bmp",
             h_up ? "up" : "dn", h_factor,
             v_up ? "up" : "dn", v_factor);
    strncat(output_filename, suffix,
            sizeof(output_filename) - strlen(output_filename) - 1);

    printf("Input  file: %s\n", input_filename);
    printf("Output file: %s\n", output_filename);

    // -------------------------------------------------------------------------
    // Open files
    // -------------------------------------------------------------------------
    FILE *Read_Handle = fopen(input_filename, "rb");
    if (Read_Handle == NULL) {
        fprintf(stderr, "Error: could not open input file '%s'.\n", input_filename);
        return 1;
    }

    FILE *Write_Handle = fopen(output_filename, "wb");
    if (Write_Handle == NULL) {
        fprintf(stderr, "Error: could not open output file '%s'.\n", output_filename);
        fclose(Read_Handle);
        return 1;
    }

    // -------------------------------------------------------------------------
    // Read BMP file header
    // -------------------------------------------------------------------------
    unsigned char  magic_identifier[2];
    unsigned int   file_size_in_bytes;
    unsigned short reserved1;
    unsigned short reserved2;
    unsigned int   offset_to_image_in_bytes;
    unsigned int   header_size_in_bytes;
    unsigned int   width_of_image;
    unsigned int   height_of_image;
    unsigned short number_of_colour_planes;
    unsigned short bits_per_pixel;
    unsigned int   compression_type;
    unsigned int   image_size_in_bytes;
    unsigned int   x_resolution;
    unsigned int   y_resolution;
    unsigned int   number_of_colours;
    unsigned int   important_colours;

    fread(magic_identifier,          sizeof(unsigned char), 2, Read_Handle);
    fread(&file_size_in_bytes,       sizeof(unsigned char), 4, Read_Handle);
    fread(&reserved1,                sizeof(unsigned char), 2, Read_Handle);
    fread(&reserved2,                sizeof(unsigned char), 2, Read_Handle);
    fread(&offset_to_image_in_bytes, sizeof(unsigned char), 4, Read_Handle);
    fread(&header_size_in_bytes,     sizeof(unsigned char), 4, Read_Handle);
    fread(&width_of_image,           sizeof(unsigned char), 4, Read_Handle);
    fread(&height_of_image,          sizeof(unsigned char), 4, Read_Handle);
    fread(&number_of_colour_planes,  sizeof(unsigned char), 2, Read_Handle);
    fread(&bits_per_pixel,           sizeof(unsigned char), 2, Read_Handle);
    fread(&compression_type,         sizeof(unsigned char), 4, Read_Handle);
    fread(&image_size_in_bytes,      sizeof(unsigned char), 4, Read_Handle);
    fread(&x_resolution,             sizeof(unsigned char), 4, Read_Handle);
    fread(&y_resolution,             sizeof(unsigned char), 4, Read_Handle);
    fread(&number_of_colours,        sizeof(unsigned char), 4, Read_Handle);
    fread(&important_colours,        sizeof(unsigned char), 4, Read_Handle);

    if (magic_identifier[0] != 'B' || magic_identifier[1] != 'M') {
        fprintf(stderr, "Error: '%s' is not a valid BMP file.\n", input_filename);
        fclose(Read_Handle);
        fclose(Write_Handle);
        return 1;
    }
    if (bits_per_pixel != 24 && bits_per_pixel != 32) {
        fprintf(stderr, "Error: only 24 bpp and 32 bpp BMP files are supported "
                        "(file is %u bpp).\n", bits_per_pixel);
        fclose(Read_Handle);
        fclose(Write_Handle);
        return 1;
    }
    if (compression_type != 0) {
        fprintf(stderr, "Error: only uncompressed BMP files are supported.\n");
        fclose(Read_Handle);
        fclose(Write_Handle);
        return 1;
    }

    printf("--- Input BMP ---\n");
    printf("  width:          %u\n", width_of_image);
    printf("  height:         %u\n", height_of_image);
    printf("  bits_per_pixel: %u\n", bits_per_pixel);

    /* Seek to pixel data (handles extended or non-standard headers cleanly). */
    fseek(Read_Handle, (long)offset_to_image_in_bytes, SEEK_SET);

    // -------------------------------------------------------------------------
    // Compute output dimensions
    // -------------------------------------------------------------------------
    unsigned int out_width  = h_up ? (width_of_image  * h_factor) : (width_of_image  / h_factor);
    unsigned int out_height = v_up ? (height_of_image * v_factor) : (height_of_image / v_factor);

    if (out_width == 0 || out_height == 0) {
        fprintf(stderr, "Error: output dimensions would be zero (%u × %u).  "
                        "Scale factor too large for this image.\n", out_width, out_height);
        fclose(Read_Handle);
        fclose(Write_Handle);
        return 1;
    }
    if (out_width > MAX_SCREEN_WIDTH || out_height > MAX_SCREEN_HEIGHT) {
        fprintf(stderr, "Error: output dimensions %u × %u exceed the maximum "
                        "%u × %u.\n", out_width, out_height,
                        MAX_SCREEN_WIDTH, MAX_SCREEN_HEIGHT);
        fclose(Read_Handle);
        fclose(Write_Handle);
        return 1;
    }

    printf("--- Output BMP ---\n");
    printf("  width:  %u → %u\n", width_of_image,  out_width);
    printf("  height: %u → %u\n", height_of_image, out_height);

    write_bmp_header(Write_Handle, out_width, out_height, x_resolution, y_resolution);

    // -------------------------------------------------------------------------
    // Static line buffers (placed in BSS, not on the stack)
    //
    // raw_row  – one input row as read from the file (width_of_image pixels)
    // h_row    – one row after horizontal scaling     (out_width pixels)
    // line_x   – vertical pipeline: previous-previous h-scaled row
    // line_y   – vertical pipeline: previous           h-scaled row
    // line_z   – vertical pipeline: current            h-scaled row
    // -------------------------------------------------------------------------
    static unsigned int raw_row[MAX_SCREEN_WIDTH][COLOR_CHANNELS];
    static unsigned int h_row  [MAX_SCREEN_WIDTH][COLOR_CHANNELS];
    static unsigned int line_x [MAX_SCREEN_WIDTH][COLOR_CHANNELS];
    static unsigned int line_y [MAX_SCREEN_WIDTH][COLOR_CHANNELS];
    static unsigned int line_z [MAX_SCREEN_WIDTH][COLOR_CHANNELS];

    unsigned int h_width; /* width of row after horizontal scaling (= out_width) */

    // -------------------------------------------------------------------------
    // Vertical down-scaling tracking
    //
    // next_v_row: the input row index at which the next output row is produced.
    // Sampling positions: v_factor-1, 2*v_factor-1, 3*v_factor-1, …
    // This mirrors the vertical_down_scaler.c logic exactly.
    // -------------------------------------------------------------------------
    unsigned int next_v_row = v_factor - 1;  /* used only when v_up == 0 */

    // -------------------------------------------------------------------------
    // Seed the vertical pipeline with the first input row.
    //
    // Setting X = Y = Z = h_scaled(row 0) provides correct symmetric boundary
    // mirroring at the top of the image for both up and down scalers.
    //   • For v_up:   the emit at row 1 uses (row0, row0, row1), treating row0
    //                 as if it were preceded by a copy of itself.
    //   • For v_down: if the first output row is at index 0 (scale=1), Z is
    //                 ready; otherwise the shift loop correctly initialises the
    //                 window before the first output is produced.
    // -------------------------------------------------------------------------
    read_bmp_row(Read_Handle, raw_row, width_of_image, bits_per_pixel);
    if (h_up)
        h_scale_up_row  (raw_row, width_of_image, h_factor, h_row, &h_width);
    else
        h_scale_down_row(raw_row, width_of_image, h_factor, h_row, &h_width);

    copy_row(line_x, h_row, h_width);
    copy_row(line_y, h_row, h_width);
    copy_row(line_z, h_row, h_width);

    // -------------------------------------------------------------------------
    // Main processing loop  (rows 1 .. height_of_image - 1)
    //
    // For vertical UP scaling:
    //   • v_up_emit_rows() is called once per input row.  It writes v_factor
    //     output rows and advances the pipeline (X←Y, Y←Z) internally.
    //   • The caller loads each new input row into Z before the next call.
    //   • After the loop, one additional flush call handles the last row with
    //     symmetric bottom-boundary padding.
    //
    // For vertical DOWN scaling:
    //   • The three-row window is shifted manually (X←Y, Y←Z, Z←new row).
    //   • When the current row index equals next_v_row the filtered row is
    //     written and next_v_row is advanced by v_factor.
    //   • The first output row's "X" context is line_z from the seed (row 0),
    //     giving FILTER(row0, row0, row1) for the scale=2 case — correct
    //     symmetric top-boundary treatment.
    // -------------------------------------------------------------------------
    unsigned int row;
    for (row = 1; row < height_of_image; row++) {
        /* Read and horizontally scale the next input row into h_row / h_width. */
        read_bmp_row(Read_Handle, raw_row, width_of_image, bits_per_pixel);
        if (h_up)
            h_scale_up_row  (raw_row, width_of_image, h_factor, h_row, &h_width);
        else
            h_scale_down_row(raw_row, width_of_image, h_factor, h_row, &h_width);

        if (v_up) {
            /* ----------------------------------------------------------------
             * Vertical UP: load new row into Z and emit v_factor output rows.
             *
             * v_up_emit_rows() shifts X←Y, Y←Z at its conclusion, so on the
             * next iteration we only need to write a new value into Z.
             * ---------------------------------------------------------------- */
            copy_row(line_z, h_row, h_width);
            v_up_emit_rows(line_x, line_y, line_z, h_width, v_factor, Write_Handle);

        } else {
            /* ----------------------------------------------------------------
             * Vertical DOWN: slide the three-row window forward then check
             * whether the current row is scheduled for output.
             * ---------------------------------------------------------------- */
            copy_row(line_x, line_y, h_width);
            copy_row(line_y, line_z, h_width);
            copy_row(line_z, h_row,  h_width);

            if (row == next_v_row) {
                write_filtered_row(Write_Handle, line_x, line_y, line_z, h_width);
                next_v_row += v_factor;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Flush the final output row (vertical UP only).
    //
    // After the loop, line_y holds the last real input row and line_z was set
    // to that same row on the last iteration.  Calling v_up_emit_rows with
    // (line_y, line_z, line_z) mirrors the bottom boundary symmetrically,
    // identical to the top-boundary treatment at the seed step.
    // -------------------------------------------------------------------------
    if (v_up) {
        v_up_emit_rows(line_y, line_z, line_z, h_width, v_factor, Write_Handle);
    }

    fclose(Read_Handle);
    fclose(Write_Handle);

    printf("Done.\n");
    return 0;
}