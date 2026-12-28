/* SDL3 glue for nes.blood. Emulation stays in Blood. */
#include <SDL3/SDL.h>
#include <locale.h>
#include <stdint.h>
#include <string.h>

#define NES_PATH_MAX 4096
#define NES_AUDIO_CAP_BYTES 9600
#define NES_STICK_DEADZONE 12000

static SDL_Window *g_window;
static SDL_Renderer *g_renderer;
static SDL_Texture *g_texture;
static SDL_AudioStream *g_audio;
static SDL_Gamepad *g_pad[2];
static SDL_Mutex *g_lock;
static SDL_Scancode g_bind[2][8];
static SDL_GamepadButton g_gp[2][8];
static int g_aspect_43, g_dialog_open, g_drop_ready;
static char g_drop[NES_PATH_MAX];
static const SDL_DialogFileFilter g_filters[] = { { "NES ROM", "nes;zip;NES;ZIP" } };

static int ascii_eq(const char *a, const char *b) {
    for (; *a && *b; a++, b++) {
        unsigned char ca = (unsigned char)*a, cb = (unsigned char)*b;
        if ((ca >= 'A' && ca <= 'Z' ? ca + 32 : ca) != (cb >= 'A' && cb <= 'Z' ? cb + 32 : cb)) return 0;
    }
    return *a == *b;
}

static SDL_Scancode lookup_scancode(const char *name) {
    if (!name || !name[0]) return SDL_SCANCODE_UNKNOWN;
    SDL_Scancode sc = SDL_GetScancodeFromName(name);
    if (sc != SDL_SCANCODE_UNKNOWN) return sc;
    SDL_Keycode key = SDL_GetKeyFromName(name);
    if (key != SDLK_UNKNOWN && (sc = SDL_GetScancodeFromKey(key, NULL)) != SDL_SCANCODE_UNKNOWN) return sc;
    for (int i = 1; i < SDL_SCANCODE_COUNT; i++) {
        const char *sn = SDL_GetScancodeName((SDL_Scancode)i);
        const char *kn = SDL_GetKeyName(SDL_GetKeyFromScancode((SDL_Scancode)i, SDL_KMOD_NONE, false));
        if ((sn && sn[0] && ascii_eq(sn, name)) || (kn && kn[0] && ascii_eq(kn, name))) return (SDL_Scancode)i;
    }
    return SDL_SCANCODE_UNKNOWN;
}

void nes_sdl_reset_binds(void) {
    static const SDL_Scancode def[2][8] = {
        { SDL_SCANCODE_X, SDL_SCANCODE_Z, SDL_SCANCODE_RSHIFT, SDL_SCANCODE_RETURN,
          SDL_SCANCODE_UP, SDL_SCANCODE_DOWN, SDL_SCANCODE_LEFT, SDL_SCANCODE_RIGHT },
        { SDL_SCANCODE_H, SDL_SCANCODE_G, SDL_SCANCODE_U, SDL_SCANCODE_O,
          SDL_SCANCODE_I, SDL_SCANCODE_K, SDL_SCANCODE_J, SDL_SCANCODE_L } };
    memcpy(g_bind, def, sizeof(def));
    static const SDL_GamepadButton gp_def[8] = {
        SDL_GAMEPAD_BUTTON_SOUTH, SDL_GAMEPAD_BUTTON_EAST, SDL_GAMEPAD_BUTTON_BACK, SDL_GAMEPAD_BUTTON_START,
        SDL_GAMEPAD_BUTTON_DPAD_UP, SDL_GAMEPAD_BUTTON_DPAD_DOWN, SDL_GAMEPAD_BUTTON_DPAD_LEFT, SDL_GAMEPAD_BUTTON_DPAD_RIGHT };
    memcpy(g_gp[0], gp_def, sizeof(gp_def));
    memcpy(g_gp[1], gp_def, sizeof(gp_def));
}

int nes_sdl_bind_gamepad(int p, int btn, const uint8_t *name) {
    if (p < 0 || p > 1 || btn < 0 || btn > 7 || !name) return 0;
    /* Accept friendly SDL_GamepadButton enum names (SOUTH, DPAD_UP, ...)
       in addition to SDL mapping strings (a, dpup, ...). */
    static const struct { const char *name; SDL_GamepadButton button; } aliases[] = {
        { "SOUTH", SDL_GAMEPAD_BUTTON_SOUTH }, { "EAST", SDL_GAMEPAD_BUTTON_EAST },
        { "WEST", SDL_GAMEPAD_BUTTON_WEST }, { "NORTH", SDL_GAMEPAD_BUTTON_NORTH },
        { "BACK", SDL_GAMEPAD_BUTTON_BACK }, { "GUIDE", SDL_GAMEPAD_BUTTON_GUIDE },
        { "START", SDL_GAMEPAD_BUTTON_START }, { "LEFTSTICK", SDL_GAMEPAD_BUTTON_LEFT_STICK },
        { "RIGHTSTICK", SDL_GAMEPAD_BUTTON_RIGHT_STICK }, { "LEFTSHOULDER", SDL_GAMEPAD_BUTTON_LEFT_SHOULDER },
        { "RIGHTSHOULDER", SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER }, { "DPAD_UP", SDL_GAMEPAD_BUTTON_DPAD_UP },
        { "DPAD_DOWN", SDL_GAMEPAD_BUTTON_DPAD_DOWN }, { "DPAD_LEFT", SDL_GAMEPAD_BUTTON_DPAD_LEFT },
        { "DPAD_RIGHT", SDL_GAMEPAD_BUTTON_DPAD_RIGHT },
    };
    for (size_t i = 0; i < sizeof(aliases) / sizeof(aliases[0]); i++)
        if (ascii_eq((const char *)name, aliases[i].name)) { g_gp[p][btn] = aliases[i].button; return 1; }
    SDL_GamepadButton b = SDL_GetGamepadButtonFromString((const char *)name);
    return b == SDL_GAMEPAD_BUTTON_INVALID ? 0 : (g_gp[p][btn] = b, 1);
}

int nes_sdl_bind_key(int p, int btn, const uint8_t *name) {
    if (p < 0 || p > 1 || btn < 0 || btn > 7 || !name) return 0;
    SDL_Scancode sc = lookup_scancode((const char *)name);
    return sc == SDL_SCANCODE_UNKNOWN ? 0 : (g_bind[p][btn] = sc, 1);
}

static void store_drop(const char *path) {
    if (!path || !path[0]) return;
    size_t n = strlen(path); if (n >= NES_PATH_MAX) n = NES_PATH_MAX - 1;
    if (g_lock) SDL_LockMutex(g_lock);
    memcpy(g_drop, path, n); g_drop[n] = 0; g_drop_ready = 1;
    if (g_lock) SDL_UnlockMutex(g_lock);
}

static void SDLCALL on_dialog(void *u, const char * const *files, int filter) {
    (void)u; (void)filter;
    if (g_lock) SDL_LockMutex(g_lock);
    g_dialog_open = 0;
    if (g_lock) SDL_UnlockMutex(g_lock);
    if (files && files[0]) store_drop(files[0]);
}

static void open_dialog(void) {
    if (!g_window) return;
    if (g_lock) SDL_LockMutex(g_lock);
    int busy = g_dialog_open; if (!busy) g_dialog_open = 1;
    if (g_lock) SDL_UnlockMutex(g_lock);
    if (!busy) SDL_ShowOpenFileDialog(on_dialog, NULL, g_window, g_filters, 1, NULL, false);
}

static int pad_slot(SDL_JoystickID id) {
    for (int i = 0; i < 2; i++) if (g_pad[i] && SDL_GetGamepadID(g_pad[i]) == id) return i;
    return -1;
}

static void open_gamepad(SDL_JoystickID id) {
    if (pad_slot(id) >= 0) return;
    for (int i = 0; i < 2; i++) if (!g_pad[i]) { g_pad[i] = SDL_OpenGamepad(id); return; }
}

static void apply_aspect(void) {
    if (g_renderer) SDL_SetRenderLogicalPresentation(g_renderer, g_aspect_43 ? 293 : 256, 240,
        g_aspect_43 ? SDL_LOGICAL_PRESENTATION_LETTERBOX : SDL_LOGICAL_PRESENTATION_INTEGER_SCALE);
}

static uint8_t read_pad(int p, const bool *kb, int blk0, int blk1) {
    uint8_t b = 0;
    if (kb) for (int i = 0; i < 8; i++)
        if (kb[g_bind[p][i]] && !((p == 0 && i == 3 && blk0) || (p == 1 && i == 3 && blk1))) b |= (uint8_t)(1u << i);
    if (g_pad[p]) {
        for (int i = 0; i < 8; i++) if (SDL_GetGamepadButton(g_pad[p], g_gp[p][i])) b |= (uint8_t)(1u << i);
        Sint16 ax = SDL_GetGamepadAxis(g_pad[p], SDL_GAMEPAD_AXIS_LEFTX), ay = SDL_GetGamepadAxis(g_pad[p], SDL_GAMEPAD_AXIS_LEFTY);
        b |= (uint8_t)((ay < -NES_STICK_DEADZONE ? 0x10 : ay > NES_STICK_DEADZONE ? 0x20 : 0) |
                       (ax < -NES_STICK_DEADZONE ? 0x40 : ax > NES_STICK_DEADZONE ? 0x80 : 0));
    }
    return b;
}

void nes_sdl_close(void) {
    for (int i = 0; i < 2; i++) if (g_pad[i]) { SDL_CloseGamepad(g_pad[i]); g_pad[i] = NULL; }
    if (g_audio) { SDL_DestroyAudioStream(g_audio); g_audio = NULL; }
    if (g_texture) { SDL_DestroyTexture(g_texture); g_texture = NULL; }
    if (g_renderer) { SDL_DestroyRenderer(g_renderer); g_renderer = NULL; }
    if (g_window) { SDL_DestroyWindow(g_window); g_window = NULL; }
    // g_lock is intentionally not destroyed: a pending file-dialog callback
    // may still lock it after close, and the process is exiting anyway.
    SDL_Quit();
}
int nes_sdl_open(int scale, int mute) {
    (void)mute; setlocale(LC_ALL, "");
    SDL_SetAppMetadata("nes.blood", "1.0.0", "com.github.amscotti.nes.blood");
    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) return 0;
    if (!(g_lock = SDL_CreateMutex())) { nes_sdl_close(); return 0; }
    SDL_LockMutex(g_lock); g_drop[0] = 0; g_drop_ready = 0; g_dialog_open = 0; SDL_UnlockMutex(g_lock);
    g_aspect_43 = 0; g_pad[0] = g_pad[1] = NULL; nes_sdl_reset_binds();
    if (scale < 1) scale = 3;
    g_window = SDL_CreateWindow("nes.blood", 256 * scale, 240 * scale, SDL_WINDOW_RESIZABLE);
    if (!(g_renderer = g_window ? SDL_CreateRenderer(g_window, NULL) : NULL)) { nes_sdl_close(); return 0; }
    apply_aspect();
    if (!(g_texture = SDL_CreateTexture(g_renderer, SDL_PIXELFORMAT_RGB24, SDL_TEXTUREACCESS_STREAMING, 256, 240))) { nes_sdl_close(); return 0; }
    SDL_SetTextureScaleMode(g_texture, SDL_SCALEMODE_NEAREST);
    if ((g_audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &(SDL_AudioSpec){ SDL_AUDIO_S16, 1, 48000 }, NULL, NULL)))
        SDL_ResumeAudioStreamDevice(g_audio);
    int count = 0; SDL_JoystickID *ids = SDL_GetGamepads(&count);
    if (ids) { for (int i = 0; i < count; i++) open_gamepad(ids[i]); SDL_free(ids); }
    return 1;
}

void nes_sdl_set_title(const uint8_t *t) { if (g_window && t) SDL_SetWindowTitle(g_window, (const char *)t); }
void nes_sdl_clear_audio(void) { if (g_audio) SDL_ClearAudioStream(g_audio); }
int nes_sdl_aspect_43(void) { return g_aspect_43; }
void nes_sdl_set_aspect(int on) { g_aspect_43 = on ? 1 : 0; apply_aspect(); }
void nes_sdl_set_fullscreen(int on) { if (g_window) SDL_SetWindowFullscreen(g_window, on != 0); }
int nes_sdl_fullscreen(void) { return g_window && (SDL_GetWindowFlags(g_window) & SDL_WINDOW_FULLSCREEN) ? 1 : 0; }
void nes_sdl_delay_ms(int ms) { if (ms > 0) SDL_Delay((Uint32)ms); }
uint64_t nes_sdl_ticks_ns(void) { return SDL_GetTicksNS(); }

int nes_sdl_take_path(uint8_t *path) {
    int n = 0; if (!path) return 0;
    if (g_lock) SDL_LockMutex(g_lock);
    if (g_drop_ready) { n = (int)strlen(g_drop); memcpy(path, g_drop, (size_t)n); g_drop_ready = 0; g_drop[0] = 0; }
    if (g_lock) SDL_UnlockMutex(g_lock);
    return n;
}

/* hotkeys[0]: 1 pause, 2 reset, 4 save, 8 load, 16 shot, 32 rewind, 64 flush, 128 fast.
   hotkeys[1]: slot 1-9. hotkeys[2]: 1 full, 2 aspect, 4 open, 8 mute, 16 step, 32 vol-, 64 vol+. */
int nes_sdl_poll(uint8_t *buttons, uint8_t *hotkeys) {
    if (!buttons || !hotkeys) return 0;
    SDL_Event e; hotkeys[0] = hotkeys[1] = hotkeys[2] = 0;
    while (SDL_PollEvent(&e)) {
        if (e.type == SDL_EVENT_QUIT) return 1;
        if (e.type == SDL_EVENT_DROP_FILE && e.drop.data) store_drop(e.drop.data);
        else if (e.type == SDL_EVENT_GAMEPAD_ADDED) open_gamepad(e.gdevice.which);
        else if (e.type == SDL_EVENT_GAMEPAD_REMOVED) { int s = pad_slot(e.gdevice.which); if (s >= 0) { SDL_CloseGamepad(g_pad[s]); g_pad[s] = NULL; } }
        else if (e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat) {
            SDL_Keycode k = e.key.key; SDL_Keymod km = e.key.mod;
            if (k == SDLK_ESCAPE) return 1;
            if (k == SDLK_P) hotkeys[0] |= 1; else if (k == SDLK_R) hotkeys[0] |= 2;
            else if (k == SDLK_F5) hotkeys[0] |= 4; else if (k == SDLK_F7 || k == SDLK_F9) hotkeys[0] |= 8;
            else if (k == SDLK_F12) hotkeys[0] |= 16; else if (k == SDLK_F6) hotkeys[0] |= 64;
            else if (k == SDLK_M) hotkeys[2] |= 8; else if (k == SDLK_PERIOD) hotkeys[2] |= 16;
            else if (k == SDLK_MINUS) hotkeys[2] |= 32; else if (k == SDLK_EQUALS) hotkeys[2] |= 64;
            else if (k >= SDLK_1 && k <= SDLK_9) hotkeys[1] = (uint8_t)(k - SDLK_1 + 1);
            else if (k >= SDLK_F1 && k <= SDLK_F4) hotkeys[1] = (uint8_t)(k - SDLK_F1 + 1);
            else if (k == SDLK_F10) { g_aspect_43 = !g_aspect_43; apply_aspect(); hotkeys[2] |= 2; }
            else if (k == SDLK_F11 || (k == SDLK_RETURN && (km & SDL_KMOD_ALT))) { if (g_window) SDL_SetWindowFullscreen(g_window, !(SDL_GetWindowFlags(g_window) & SDL_WINDOW_FULLSCREEN)); hotkeys[2] |= 1; }
            else if (k == SDLK_O && (km & (SDL_KMOD_CTRL | SDL_KMOD_GUI))) { open_dialog(); hotkeys[2] |= 4; }
        }
    }
    const bool *kb = SDL_GetKeyboardState(NULL); SDL_Keymod mod = SDL_GetModState();
    buttons[0] = read_pad(0, kb, (mod & SDL_KMOD_ALT) != 0, (mod & (SDL_KMOD_CTRL | SDL_KMOD_GUI)) != 0);
    buttons[1] = read_pad(1, kb, (mod & SDL_KMOD_ALT) != 0, (mod & (SDL_KMOD_CTRL | SDL_KMOD_GUI)) != 0);
    if (kb[SDL_SCANCODE_BACKSPACE]) hotkeys[0] |= 32;
    if (kb[SDL_SCANCODE_TAB]) hotkeys[0] |= 128;
    return 0;
}

void nes_sdl_present(const uint8_t *rgb) {
    if (!rgb || !g_texture || !g_renderer) return;
    SDL_UpdateTexture(g_texture, NULL, rgb, 256 * 3);
    SDL_RenderClear(g_renderer); SDL_RenderTexture(g_renderer, g_texture, NULL, NULL); SDL_RenderPresent(g_renderer);
}

/* Audio/gamepad-only entry points for frontends without an SDL window
   (the pkg/ui GUI): init just the audio + gamepad subsystems. */
int nes_sdl_open_audio(void) {
    if (g_audio) return 1;
    if (!SDL_Init(SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) return 0;
    if (!g_lock) g_lock = SDL_CreateMutex();
    if (!g_lock) return 0;
    nes_sdl_reset_binds();
    if (!(g_audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &(SDL_AudioSpec){ SDL_AUDIO_S16, 1, 48000 }, NULL, NULL))) return 0;
    SDL_ResumeAudioStreamDevice(g_audio);
    int count = 0; SDL_JoystickID *ids = SDL_GetGamepads(&count);
    if (ids) { for (int i = 0; i < count; i++) open_gamepad(ids[i]); SDL_free(ids); }
    return 1;
}
int nes_sdl_poll_pads(uint8_t *buttons) {
    if (!buttons) return 0;
    buttons[0] = buttons[1] = 0;
    SDL_Event e;
    while (SDL_PollEvent(&e)) {
        if (e.type == SDL_EVENT_GAMEPAD_ADDED) open_gamepad(e.gdevice.which);
        else if (e.type == SDL_EVENT_GAMEPAD_REMOVED) { int s = pad_slot(e.gdevice.which); if (s >= 0) { SDL_CloseGamepad(g_pad[s]); g_pad[s] = NULL; } }
    }
    buttons[0] = read_pad(0, NULL, 0, 0);
    buttons[1] = read_pad(1, NULL, 0, 0);
    return 1;
}
void nes_sdl_close_audio(void) {
    if (g_audio) { SDL_DestroyAudioStream(g_audio); g_audio = NULL; }
    SDL_QuitSubSystem(SDL_INIT_AUDIO | SDL_INIT_GAMEPAD);
}

void nes_sdl_queue_audio(const int16_t *samples, int count) {
    if (!g_audio || count <= 0) return;
    int queued = SDL_GetAudioStreamQueued(g_audio), room = NES_AUDIO_CAP_BYTES - (queued > 0 ? queued : 0);
    if (room <= 0) return;
    int bytes = count * (int)sizeof(int16_t), keep = (bytes < room ? bytes : room) & ~(int)(sizeof(int16_t) - 1);
    if (keep > 0) SDL_PutAudioStreamData(g_audio, samples, keep);
}
