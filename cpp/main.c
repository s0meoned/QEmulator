#include "SDL.h"
int main(int argc, char *argv[]) {
    SDL_Init(SDL_INIT_VIDEO);
    SDL_Window *w = SDL_CreateWindow("tes", 0, 0, 640, 480, SDL_WINDOW_FULLSCREEN);
    SDL_Renderer *r = SDL_CreateRenderer(w, -1, 0);
    SDL_Rect box = {100, 100, 200, 200};
    int running = 1;
    while (running) {
        SDL_Event e;
        int width, height;
        SDL_GetRendererOutputSize(r, &width, &height);
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_QUIT) running = 0;
            if (e.type == SDL_FINGERDOWN || e.type == SDL_FINGERMOTION) {
                box.x = (int)(e.tfinger.x * width) - 100;
                box.y = (int)(e.tfinger.y * height) - 100;
            }
        }
        SDL_SetRenderDrawColor(r, 20, 20, 30, 255);
        SDL_RenderClear(r);
        SDL_SetRenderDrawColor(r, 120, 160, 255, 255);
        SDL_RenderFillRect(r, &box);
        SDL_RenderPresent(r);
        SDL_Delay(16);
    }
    SDL_Quit();
    return 0;
}
