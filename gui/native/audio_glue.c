/* Audio/gamepad-only SDL glue for the pkg/ui frontend (no SDL window).
   Mirrors the pad mapping and audio queue policy in native/sdl_glue.c. */
#include <SDL3/SDL.h>
#include <stdint.h>

/* The GUI turn pump drains irregularly (uploads, file IO between turns),
   so allow roughly a second of queued samples instead of the SDL
   frontend's tight 9600-byte window cap. Steady-state latency stays at
   about one frame because we only queue what the APU produced. */
#define NES_AUDIO_CAP_BYTES 65536
#define NES_STICK_DEADZONE 12000

static SDL_AudioStream *g_audio;
static SDL_Gamepad *g_pad[2];

static int pad_slot(SDL_JoystickID id) {
    for (int i = 0; i < 2; i++) if (g_pad[i] && SDL_GetGamepadID(g_pad[i]) == id) return i;
    return -1;
}

static void open_gamepad(SDL_JoystickID id) {
    if (pad_slot(id) >= 0) return;
    for (int i = 0; i < 2; i++) if (!g_pad[i]) { g_pad[i] = SDL_OpenGamepad(id); return; }
}

int nes_sdl_open_audio(void) {
    if (g_audio) return 1;
    if (!SDL_Init(SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) return 0;
    g_pad[0] = g_pad[1] = NULL;
    if (!(g_audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &(SDL_AudioSpec){ SDL_AUDIO_S16, 1, 48000 }, NULL, NULL))) return 0;
    SDL_ResumeAudioStreamDevice(g_audio);
    int count = 0; SDL_JoystickID *ids = SDL_GetGamepads(&count);
    if (ids) { for (int i = 0; i < count; i++) open_gamepad(ids[i]); SDL_free(ids); }
    return 1;
}

int nes_sdl_poll_pads(uint8_t *buttons) {
    static const SDL_GamepadButton gp[8] = {
        SDL_GAMEPAD_BUTTON_SOUTH, SDL_GAMEPAD_BUTTON_EAST, SDL_GAMEPAD_BUTTON_BACK, SDL_GAMEPAD_BUTTON_START,
        SDL_GAMEPAD_BUTTON_DPAD_UP, SDL_GAMEPAD_BUTTON_DPAD_DOWN, SDL_GAMEPAD_BUTTON_DPAD_LEFT, SDL_GAMEPAD_BUTTON_DPAD_RIGHT };
    if (!buttons) return 0;
    buttons[0] = buttons[1] = 0;
    SDL_Event e;
    while (SDL_PollEvent(&e)) {
        if (e.type == SDL_EVENT_GAMEPAD_ADDED) open_gamepad(e.gdevice.which);
        else if (e.type == SDL_EVENT_GAMEPAD_REMOVED) { int s = pad_slot(e.gdevice.which); if (s >= 0) { SDL_CloseGamepad(g_pad[s]); g_pad[s] = NULL; } }
    }
    for (int p = 0; p < 2; p++) {
        if (!g_pad[p]) continue;
        uint8_t b = 0;
        for (int i = 0; i < 8; i++) if (SDL_GetGamepadButton(g_pad[p], gp[i])) b |= (uint8_t)(1u << i);
        Sint16 ax = SDL_GetGamepadAxis(g_pad[p], SDL_GAMEPAD_AXIS_LEFTX), ay = SDL_GetGamepadAxis(g_pad[p], SDL_GAMEPAD_AXIS_LEFTY);
        b |= (uint8_t)((ay < -NES_STICK_DEADZONE ? 0x10 : ay > NES_STICK_DEADZONE ? 0x20 : 0) |
                       (ax < -NES_STICK_DEADZONE ? 0x40 : ax > NES_STICK_DEADZONE ? 0x80 : 0));
        buttons[p] = b;
    }
    return 1;
}

void nes_sdl_close_audio(void) {
    for (int i = 0; i < 2; i++) if (g_pad[i]) { SDL_CloseGamepad(g_pad[i]); g_pad[i] = NULL; }
    if (g_audio) { SDL_DestroyAudioStream(g_audio); g_audio = NULL; }
    SDL_QuitSubSystem(SDL_INIT_AUDIO | SDL_INIT_GAMEPAD);
}

void nes_sdl_queue_audio(const int16_t *samples, int count) {
    if (!g_audio || !samples || count <= 0) return;
    int queued = SDL_GetAudioStreamQueued(g_audio), room = NES_AUDIO_CAP_BYTES - (queued > 0 ? queued : 0);
    if (room <= 0) return;
    int bytes = count * (int)sizeof(int16_t), keep = (bytes < room ? bytes : room) & ~(int)(sizeof(int16_t) - 1);
    if (keep > 0) SDL_PutAudioStreamData(g_audio, samples, keep);
}
