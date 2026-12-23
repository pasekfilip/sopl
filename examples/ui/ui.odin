package examples_ui

import "core:fmt"
import "core:os"
import "core:mem"
import "base:runtime"
import "core:strings"
import s "../.."
import "../../aseprite"

Vec2 :: s.Vec2
Rect :: s.Rect
p :: fmt.println

main :: proc() {
    s.init_window(1280, 720, "ui")
    ctx: s.UI_Context
    s.ui_init(&ctx)

    dd: bool
    for s.update() {
        s.clear_background(s.DARKGRAY)
        // mouse_pos := s.get_mouse_position()
        ctx.mouse_pos = s.IVec2(s.screen_to_camera(s.get_mouse_position(), {zoom = 3}))
        // ctx.mouse_pos = s.IVec2(s.get_mouse_position())
        s.set_camera({ zoom = 3 })
        s.begin_window(&ctx, "Tools", {50, 50, 420, 360})
        if s.ui_button(&ctx, "Polygon") {
            s.draw_text("yes", {0, 0}, 2)
        }
        s.ui_button(&ctx, "Player")

        s.ui_checkbox(&ctx, "Draw grid", &dd)

        s.ui_draw(&ctx)
        s.present()
    }
}
