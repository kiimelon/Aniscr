#define SDL_MAIN_HANDLED

#include <SDL.h>
#include <stdio.h>
#include <stdlib.h>

int main(void)
{
    SDL_SetMainReady();

    if (SDL_Init(SDL_INIT_TIMER | SDL_INIT_EVENTS)) {
        fprintf(stderr, "%s\n", SDL_GetError());
        return 1;
    }

    SDL_version version;

    SDL_GetVersion(&version);

    printf("SDL version: %u.%u.%u\n",
           version.major, version.minor, version.patch);

    SDL_Surface *surface =
        SDL_CreateRGBSurfaceWithFormat(
            0, 64, 64, 32, SDL_PIXELFORMAT_RGBA32
        );

    if (!surface) return 2;

    Uint32 color = SDL_MapRGBA(
        surface->format, 20, 80, 160, 255
    );

    if (SDL_FillRect(surface, NULL, color))
        return 3;

    Uint32 pixel = ((Uint32 *)surface->pixels)[0];

    if (pixel != color) return 4;

    SDL_FreeSurface(surface);

    Uint32 type = SDL_RegisterEvents(1);

    if (type == (Uint32)-1)
        return 5;

    SDL_Event event;
    SDL_zero(event);

    event.type = type;
    event.user.code = 123;

    if (SDL_PushEvent(&event) != 1)
        return 6;

    int found = 0;

    while (SDL_PollEvent(&event)) {
        if (event.type == type &&
            event.user.code == 123) {
            found = 1;
            break;
        }
    }

    SDL_Quit();

    if (!found) return 7;

    puts("SDL surface operations: PASS");
    puts("SDL event round-trip: PASS");

    return 0;
}
