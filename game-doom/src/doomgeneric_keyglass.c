/*
 * Keyglass on-device framebuffer backend for doomgeneric (real 1993 id Software DOOM engine).
 *
 * Protocol:
 *   - Redirects stdout -> stderr on startup while keeping the original stdout pipe fd for binary
 *     KGFB frames so DOOM's startup banners never corrupt the frame stream.
 *   - Reads ASCII key lines from non-blocking stdin: `K <flux_key_index> <1|0>\n`
 *   - Writes raw RGBA8 frames to the frame pipe:
 *       "KGFB" + u16_le(width) + u16_le(height) + (width * height * 4) RGBA8 bytes.
 */

#include "doomgeneric.h"
#include "doomkeys.h"

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define KEY_QUEUE_CAP 256

typedef struct {
    int pressed;
    unsigned char key;
} key_ev_t;

static key_ev_t g_q[KEY_QUEUE_CAP];
static unsigned int g_q_head = 0;
static unsigned int g_q_tail = 0;

static int g_fb_fd = -1;
static struct timespec g_start_ts;
static char g_in_buf[512];
static size_t g_in_len = 0;
static uint8_t g_rgba_frame[8 + DOOMGENERIC_RESX * DOOMGENERIC_RESY * 4];

static void q_push(int pressed, unsigned char key) {
    if (key == 0) return;
    unsigned int next = (g_q_head + 1U) % KEY_QUEUE_CAP;
    if (next == g_q_tail) return;
    g_q[g_q_head].pressed = pressed;
    g_q[g_q_head].key = key;
    g_q_head = next;
}

/* Map Flux ANSI physical key index (0..84) -> real DOOM keycode (doomkeys.h). */
static unsigned char map_flux_key(int idx) {
    switch (idx) {
        case 0:  return KEY_ESCAPE;
        case 1:  return KEY_F1;
        case 2:  return KEY_F2;
        case 3:  return KEY_F3;
        case 4:  return KEY_F4;
        case 5:  return KEY_F5;
        case 6:  return KEY_F6;
        case 7:  return KEY_F7;
        case 8:  return KEY_F8;
        case 9:  return KEY_F9;
        case 10: return KEY_F10;
        case 11: return KEY_F11;
        case 12: return KEY_F12;

        case 17: return '1';
        case 18: return '2';
        case 19: return '3';
        case 20: return '4';
        case 21: return '5';
        case 22: return '6';
        case 23: return '7';
        case 24: return '8';
        case 25: return '9';
        case 26: return '0';
        case 27: return KEY_MINUS;
        case 28: return KEY_EQUALS;
        case 29: return KEY_BACKSPACE;

        case 31: return KEY_TAB;       /* Real DOOM Automap! */
        case 32: return 'q';
        case 33: return KEY_UPARROW;   /* W -> Forward */
        case 34: return KEY_USE;       /* E -> Open / Use */
        case 35: return 'r';
        case 36: return 't';
        case 37: return 'y';           /* Y -> Confirm Quit! */
        case 38: return 'u';
        case 39: return 'i';           /* IDDQD / IDKFA cheats! */
        case 40: return 'o';
        case 41: return 'p';

        case 47: return KEY_STRAFE_L;  /* A -> Strafe Left */
        case 48: return KEY_DOWNARROW; /* S -> Back */
        case 49: return KEY_STRAFE_R;  /* D -> Strafe Right */
        case 50: return KEY_FIRE;      /* F -> Fire! */
        case 51: return 'g';
        case 52: return 'h';
        case 53: return KEY_LEFTARROW; /* J -> Turn Left */
        case 54: return 'k';
        case 55: return KEY_RIGHTARROW;/* L -> Turn Right */
        case 58: return KEY_ENTER;

        case 60: return KEY_RSHIFT;    /* Left Shift -> Run! */
        case 61: return 'z';
        case 62: return 'x';
        case 63: return 'c';
        case 64: return 'v';
        case 65: return 'b';
        case 66: return 'n';           /* N -> Cancel Quit */
        case 67: return 'm';
        case 71: return KEY_RSHIFT;    /* Right Shift -> Run! */
        case 72: return KEY_UPARROW;

        case 74: return KEY_FIRE;      /* Left Ctrl -> Classic DOOM Fire! */
        case 75: return KEY_RALT;      /* Alt -> Strafe modifier */
        case 78: return KEY_USE;       /* Space -> Classic DOOM Open/Use! */
        case 79: return KEY_RALT;
        case 81: return KEY_FIRE;      /* Right Ctrl -> Classic DOOM Fire! */
        case 82: return KEY_LEFTARROW;
        case 83: return KEY_DOWNARROW;
        case 84: return KEY_RIGHTARROW;
        default: return 0;
    }
}

static void poll_stdin_keys(void) {
    for (;;) {
        size_t avail = sizeof(g_in_buf) - 1 - g_in_len;
        if (avail == 0) {
            g_in_len = 0;
            avail = sizeof(g_in_buf) - 1;
        }
        ssize_t n = read(STDIN_FILENO, g_in_buf + g_in_len, avail);
        if (n <= 0) {
            if (n == 0) {
                /* Parent closed stdin -> exit cleanly. */
                _exit(0);
            }
            if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) {
                break;
            }
            break;
        }
        g_in_len += (size_t)n;
        g_in_buf[g_in_len] = '\0';

        char *start = g_in_buf;
        char *nl;
        while ((nl = strchr(start, '\n')) != NULL) {
            *nl = '\0';
            int idx = -1, pr = 0;
            if (sscanf(start, "K %d %d", &idx, &pr) == 2) {
                unsigned char dk = map_flux_key(idx);
                if (dk != 0) {
                    q_push(pr ? 1 : 0, dk);
                }
                /* Also emit ASCII letter 'a'/'d'/'f'/'w'/'s'/'e' for cheat codes when pressed! */
                if (pr) {
                    if (idx == 49) q_push(1, 'd');
                    if (idx == 50) q_push(1, 'f');
                    if (idx == 47) q_push(1, 'a');
                    if (idx == 63) q_push(1, 'c');
                }
            }
            start = nl + 1;
        }
        size_t rem = g_in_len - (size_t)(start - g_in_buf);
        if (rem > 0 && start != g_in_buf) {
            memmove(g_in_buf, start, rem);
        }
        g_in_len = rem;
    }
}

static int write_all_fd(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, buf + off, len - off);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (w == 0) return -1;
        off += (size_t)w;
    }
    return 0;
}

void DG_Init(void) {
    clock_gettime(CLOCK_MONOTONIC, &g_start_ts);

    /* Keep original stdout pipe strictly for binary KGFB frames; route DOOM printf() to stderr! */
    g_fb_fd = dup(STDOUT_FILENO);
    if (g_fb_fd >= 0) {
        dup2(STDERR_FILENO, STDOUT_FILENO);
        setvbuf(stdout, NULL, _IOLBF, 0);
    }

    int flags = fcntl(STDIN_FILENO, F_GETFL, 0);
    if (flags >= 0) {
        fcntl(STDIN_FILENO, F_SETFL, flags | O_NONBLOCK);
    }

    g_rgba_frame[0] = 'K';
    g_rgba_frame[1] = 'G';
    g_rgba_frame[2] = 'F';
    g_rgba_frame[3] = 'B';
    g_rgba_frame[4] = (uint8_t)(DOOMGENERIC_RESX & 0xFF);
    g_rgba_frame[5] = (uint8_t)((DOOMGENERIC_RESX >> 8) & 0xFF);
    g_rgba_frame[6] = (uint8_t)(DOOMGENERIC_RESY & 0xFF);
    g_rgba_frame[7] = (uint8_t)((DOOMGENERIC_RESY >> 8) & 0xFF);
}

void DG_DrawFrame(void) {
    if (g_fb_fd < 0 || DG_ScreenBuffer == NULL) return;
    const size_t n = (size_t)DOOMGENERIC_RESX * (size_t)DOOMGENERIC_RESY;
    uint8_t *dst = g_rgba_frame + 8;
    for (size_t i = 0; i < n; i++) {
        uint32_t pix = DG_ScreenBuffer[i];
        dst[0] = (uint8_t)((pix >> 16) & 0xFF);
        dst[1] = (uint8_t)((pix >>  8) & 0xFF);
        dst[2] = (uint8_t)( pix        & 0xFF);
        dst[3] = 0xFF;
        dst += 4;
    }
    if (write_all_fd(g_fb_fd, g_rgba_frame, sizeof(g_rgba_frame)) != 0) {
        _exit(0);
    }
}

void DG_SleepMs(uint32_t ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000U;
    ts.tv_nsec = (long)(ms % 1000U) * 1000000L;
    nanosleep(&ts, NULL);
}

uint32_t DG_GetTicksMs(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    int64_t sec = (int64_t)now.tv_sec - (int64_t)g_start_ts.tv_sec;
    int64_t nsec = (int64_t)now.tv_nsec - (int64_t)g_start_ts.tv_nsec;
    return (uint32_t)(sec * 1000 + nsec / 1000000);
}

int DG_GetKey(int *pressed, unsigned char *key) {
    poll_stdin_keys();
    if (g_q_tail == g_q_head) return 0;
    *pressed = g_q[g_q_tail].pressed;
    *key = g_q[g_q_tail].key;
    g_q_tail = (g_q_tail + 1U) % KEY_QUEUE_CAP;
    return 1;
}

void DG_SetWindowTitle(const char *title) {
    (void)title;
}

int main(int argc, char **argv) {
    doomgeneric_Create(argc, argv);
    for (;;) {
        doomgeneric_Tick();
    }
    return 0;
}
