package microui_example

/*
    Odin's vendored microui driven by sopl.

    Frame shape:
        1. feed input    (sopl input -> mu.input_*)
        2. build the UI  (mu.begin ... widgets ... mu.end)  -> fills ctx.command_list
        3. replay        (mu.next_command -> sopl draw_rect / draw_text)
        4. s.present()

    Command_Clip maps to s.set_scissors, so text that overflows a widget is cut off.
*/

import "core:fmt"
import mu "vendor:microui"
import s "../.."

FONT_SCALE :: 2
CHAR_W     :: s.DEFAULT_FONT_WIDTH  * FONT_SCALE
CHAR_H     :: s.DEFAULT_FONT_HEIGHT * FONT_SCALE

ctx: mu.Context

// widget state lives in the game, microui only gets pointers to it
speed:       mu.Real = 50
show_grid:   bool
name_buf:    [32]u8
name_len:    int
click_count: int
bg_color     := s.DARKGRAY

main :: proc() {
    s.init_window(1280, 720, "microui", {})

    mu.init(&ctx)
    ctx.text_width  = text_width
    ctx.text_height = text_height

    // sopl's font is bigger than microui's default, grow the style to fit
    ctx.style.size.y       = CHAR_H
    ctx.style.title_height = CHAR_H + 10

    s.start_text_input()

    for s.update() {
        feed_input()

        mu.begin(&ctx)
        build_ui()
        mu.end(&ctx)

        s.clear_background(bg_color)
        if show_grid do draw_grid()
        render_ui()

        s.present()
    }
}

build_ui :: proc() {
    // the rect is only used the first frame; after that the window keeps its own (drag it)
    if mu.begin_window(&ctx, "Tools", {40, 40, 420, 360}) {
        defer mu.end_window(&ctx)

        // a row of two slots: 120px label, rest of the width for the widget
        mu.layout_row(&ctx, {120, -1})
        mu.label(&ctx, "Speed")
        mu.slider(&ctx, &speed, 0, 100)

        mu.label(&ctx, "Name")
        mu.textbox(&ctx, name_buf[:], &name_len)

        // one slot filling the whole width
        mu.layout_row(&ctx, {-1})
        mu.checkbox(&ctx, "Show grid", &show_grid)

        // three equal-ish buttons in one row
        mu.layout_row(&ctx, {120, 120, -1})
        if .SUBMIT in mu.button(&ctx, "Click") do click_count += 1
        if .SUBMIT in mu.button(&ctx, "Dark")  do bg_color = s.DARKGRAY
        if .SUBMIT in mu.button(&ctx, "Light") do bg_color = s.LIGHTGRAY

        mu.layout_row(&ctx, {-1})
        mu.label(&ctx, fmt.tprintf("clicks: %d  name: %s", click_count, string(name_buf[:name_len])))

        if .ACTIVE in mu.header(&ctx, "More") {
            mu.label(&ctx, "headers collapse")
            mu.label(&ctx, "the layout keeps flowing")
        }
    }

    // a second window: shows each window has its own layout
    if mu.begin_window(&ctx, "Info", {500, 40, 300, 140}) {
        defer mu.end_window(&ctx)
        // mu.layout_row(&ctx, {-1})
        mu.button(&ctx, "idk")
        mu.button(&ctx, "idk")
        mu.label(&ctx, s.get_fps())
        mu.label(&ctx, fmt.tprintf("speed: %.1f", speed))
    }
}

/*
    Input: microui never asks the platform for anything, it is told.
*/
MOUSE_MAP := [s.Mouse_Button]mu.Mouse {
    .LEFT   = .LEFT,
    .MIDDLE = .MIDDLE,
    .RIGHT  = .RIGHT,
}

KEY_MAP := [?]struct { sc: s.Scancode, key: mu.Key } {
    {.BACKSPACE, .BACKSPACE},
    {.DELETE,    .DELETE},
    {.RETURN,    .RETURN},
    {.LSHIFT,    .SHIFT},
    {.LCTRL,     .CTRL},
    {.LALT,      .ALT},
}

feed_input :: proc() {
    m := s.get_mouse_position()
    mx, my := i32(m.x), i32(m.y)
    mu.input_mouse_move(&ctx, mx, my)

    for btn in s.Mouse_Button {
        if s.is_mouse_button_pressed(btn)  do mu.input_mouse_down(&ctx, mx, my, MOUSE_MAP[btn])
        if s.is_mouse_button_released(btn) do mu.input_mouse_up(&ctx, mx, my, MOUSE_MAP[btn])
    }

    for k in KEY_MAP {
        if s.is_key_pressed(k.sc) do mu.input_key_down(&ctx, k.key)
        if !s.is_key_down(k.sc)   do mu.input_key_up(&ctx, k.key)
    }

    if c := s.get_char_pressed(); c != 0 {
        buf := [1]u8{c}
        mu.input_text(&ctx, string(buf[:]))
    }
}

/*
    Replay: walk the command list and turn each command into a sopl draw call.
*/
ctn := 0
render_ui :: proc() {
    cmd: ^mu.Command
    for mu.next_command(&ctx, &cmd) {
        switch c in cmd.variant {
        case ^mu.Command_Rect:
            s.draw_rect(to_rect(c.rect), to_color(c.color))
        case ^mu.Command_Text:
            s.draw_text(c.str, {f32(c.pos.x), f32(c.pos.y)}, FONT_SCALE, to_color(c.color))
        case ^mu.Command_Icon:
            draw_icon(c.id, c.rect, to_color(c.color))
        case ^mu.Command_Clip:
            s.set_scissors(to_irect(c.rect))
        case ^mu.Command_Jump:
            fmt.println("jumping")
            // next_command follows jumps itself
        }
    }
}

// sopl's font has no icon glyphs, so fake them with characters / rects
draw_icon :: proc(id: mu.Icon, r: mu.Rect, color: s.Color) {
    glyph: string
    switch id {
    case .CLOSE:     glyph = "x"
    case .COLLAPSED: glyph = ">"
    case .EXPANDED:  glyph = "v"
    case .CHECK:
        rr := to_rect(r)
        s.draw_rect(s.Rect{rr.x + rr.w/4, rr.y + rr.h/4, rr.w/2, rr.h/2}, color)
        return
    case .RESIZE, .NONE:
        return
    }
    x := f32(r.x) + f32(r.w - CHAR_W)/2
    y := f32(r.y) + f32(r.h - CHAR_H)/2
    s.draw_text(glyph, {x, y}, FONT_SCALE, color)
}

draw_grid :: proc() {
    w := f32(s.get_window_width())
    h := f32(s.get_window_height())
    step := f32(32)
    for x := f32(0); x < w; x += step do s.draw_rect(s.Rect{x, 0, 1, h}, s.GRAY)
    for y := f32(0); y < h; y += step do s.draw_rect(s.Rect{0, y, w, 1}, s.GRAY)
}

// microui measures text through these, sopl's font is monospace
text_width :: proc(font: mu.Font, str: string) -> i32 {
    return i32(len(str) * CHAR_W)
}

text_height :: proc(font: mu.Font) -> i32 {
    return CHAR_H
}

to_rect :: proc(r: mu.Rect) -> s.Rect {
    return {f32(r.x), f32(r.y), f32(r.w), f32(r.h)}
}

to_irect :: proc(r: mu.Rect) -> s.IRect {
    return {r.x, r.y, r.w, r.h}
}

to_color :: proc(c: mu.Color) -> s.Color {
    return {c.r, c.g, c.b, c.a}
}
